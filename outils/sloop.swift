// Envoie les rythmes du carnet sur la piste batterie de SLOOP (FM-1), par le protocole de son éditeur web.
// Rien n'est écrit dans la mémoire permanente du FM-1 : pour garder le rythme, SAVE sur l'appareil.
//
//   swift outils/sloop.swift info                 lit la version et les réglages (ne change rien)
//   swift outils/sloop.swift sauver [fichier]     sauvegarde la piste batterie actuelle (JSON)
//   swift outils/sloop.swift envoyer <rythme>     sauvegarde puis envoie un rythme de docs/data/rythmes.json
//   swift outils/sloop.swift restaurer <fichier>  remet une piste batterie sauvegardée
//
// Protocole : https://github.com/isod89/sloop-fm1/blob/main/web/EDITOR_PROTOCOL.md
import CoreMIDI
import Foundation

var avantDeSortir: (() -> Void)? = nil
func stop(_ m: String) -> Never { avantDeSortir?(); FileHandle.standardError.write((m + "\n").data(using: .utf8)!); exit(1) }
let racine = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()

// MARK: MIDI

func nom(_ o: MIDIObjectRef) -> String {
    var s: Unmanaged<CFString>?
    MIDIObjectGetStringProperty(o, kMIDIPropertyDisplayName, &s)
    return (s?.takeRetainedValue() as String?) ?? ""
}
let motsCles = ["felucca", "sloop", "fm-1"]
func trouve(_ n: Int, _ get: (Int) -> MIDIEndpointRef) -> MIDIEndpointRef? {
    (0..<n).map(get).first { e in motsCles.contains { nom(e).lowercased().contains($0) } }
}
guard let src = trouve(MIDIGetNumberOfSources(), MIDIGetSource),
      let dst = trouve(MIDIGetNumberOfDestinations(), MIDIGetDestination)
else { stop("FM-1 introuvable en MIDI. Est-il branché et allumé ? Fermez l'éditeur web SLOOP s'il est ouvert.") }

var client = MIDIClientRef(); MIDIClientCreate("carnet-fm1" as CFString, nil, nil, &client)
let verrou = NSLock()
var trames: [[UInt8]] = []
var enCours: [UInt8]? = nil
var entree = MIDIPortRef()
MIDIInputPortCreateWithBlock(client, "in" as CFString, &entree) { liste, _ in
    for p in liste.unsafeSequence() {
        let base = UnsafeRawPointer(p) + MemoryLayout<MIDIPacket>.offset(of: \MIDIPacket.data)!
        let octets = UnsafeRawBufferPointer(start: base, count: Int(p.pointee.length))
        verrou.lock()
        for b in octets {
            if b >= 0xF8 { continue }                       // horloge et temps réel : ignorés
            if b == 0xF0 { enCours = [b]; continue }
            guard enCours != nil else { continue }
            enCours!.append(b)
            if b == 0xF7 { trames.append(enCours!); enCours = nil }
            else if b >= 0x80 { enCours = nil }             // autre message : sysex interrompu
        }
        verrou.unlock()
    }
}
MIDIPortConnectSource(entree, src, nil)
var sortie = MIDIPortRef(); MIDIOutputPortCreate(client, "out" as CFString, &sortie)

/// Envoie F0 7D 46 4C cmd args F7 et rend les octets de la réponse après cmd.
func requete(_ cmd: UInt8, _ args: [UInt8] = [], attente: Double = 1.5) -> [UInt8]? {
    let msg: [UInt8] = [0xF0, 0x7D, 0x46, 0x4C, cmd] + args + [0xF7]
    verrou.lock(); trames.removeAll(); verrou.unlock()
    var buf = [UInt8](repeating: 0, count: 1024)
    buf.withUnsafeMutableBytes { raw in
        let l = raw.baseAddress!.assumingMemoryBound(to: MIDIPacketList.self)
        MIDIPacketListAdd(l, 1024, MIDIPacketListInit(l), 0, msg.count, msg)
        MIDISend(sortie, dst, l)
    }
    let fin = Date().addingTimeInterval(attente)
    while Date() < fin {
        verrou.lock()
        let r = trames.first { $0.count >= 6 && Array($0[1...4]) == [0x7D, 0x46, 0x4C, cmd] }
        verrou.unlock()
        if let r { return Array(r[5..<(r.count - 1)]) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
    }
    return nil
}

// MARK: Codages du protocole

func v14(_ v: Int) -> [UInt8] { let u = v + 8192; return [UInt8(u & 0x7F), UInt8((u >> 7) & 0x7F)] }
func lit14(_ b: ArraySlice<UInt8>) -> Int { Int(b[b.startIndex]) | Int(b[b.startIndex + 1]) << 7 - 8192 }
func bits7(_ v: UInt64, _ n: Int) -> [UInt8] { (0..<n).map { UInt8((v >> (7 * UInt64($0))) & 0x7F) } }
func litBits7(_ b: ArraySlice<UInt8>) -> UInt64 {
    b.enumerated().reduce(0) { $0 | UInt64($1.element) << (7 * UInt64($1.offset)) }
}
func chaines(_ b: ArraySlice<UInt8>) -> [String] {
    b.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
}

// MARK: Connaissance de l'appareil

guard let info = requete(1) else { stop("Le FM-1 ne répond pas au protocole SLOOP. Est-ce bien SLOOP qui tourne ?") }
let zero = info.firstIndex(of: 0)!
let version = String(decoding: info[..<zero], as: UTF8.self)
let (nEng, pCount, gCount, nStep) = (Int(info[zero + 1]), Int(info[zero + 2]), Int(info[zero + 3]), Int(info[zero + 4]))
let pE0 = Int(info[zero + 5])
let proto = Int(info.last!)
guard proto >= 5 else { stop("SLOOP \(version) : protocole \(proto), il faut SLOOP 2.0 ou plus récent.") }

struct Desc { let id: Int; let fmt: Int; let min: Int; let max: Int; let label: String; let valeurs: [String] }
func desc(_ scope: UInt8, _ id: Int) -> Desc? {
    guard let r = requete(5, [scope, UInt8(id)]), r.count > 9 else { return nil }
    let s = chaines(r[9...])
    return Desc(id: id, fmt: Int(r[2]), min: lit14(r[3...4]), max: lit14(r[5...6]), label: s[0],
                valeurs: Int(r[2]) == 8 ? Array(s.dropFirst(2).filter { !$0.isEmpty }) : [])
}

let BATTERIE: UInt8 = 3
let selection = requete(27).map { $0[0] } ?? 0
_ = requete(27, [BATTERIE])            // les descriptions de la piste batterie (le kit) demandent qu'elle soit choisie
avantDeSortir = { _ = requete(27, [selection]) }   // on rend la piste qui était choisie
let pDescs = (0..<pCount).compactMap { desc(0, $0) }
let gDescs = (0..<gCount).compactMap { desc(1, $0) }
func p(_ label: String) -> Desc? { pDescs.first { $0.label.uppercased() == label } }
let LEN = p("LEN"), DIV = p("DIV"), SWG = p("SWG"), KIT = pDescs.first { $0.id == pE0 }
let BPM = gDescs.first { $0.fmt == 9 }

func litParam(_ d: Desc?) -> Int? { d.flatMap { requete(31, [BATTERIE, UInt8($0.id)]) }.map { lit14($0[2...3]) } }
func ecritParam(_ d: Desc?, _ v: Int) { if let d { _ = requete(31, [BATTERIE, UInt8(d.id)] + v14(v)) } }

// MARK: Pas de batterie

struct Pas: Codable { var on: UInt64; var lvl: UInt64; var rat: UInt64 }
func litPas(_ i: Int) -> Pas? {
    guard let r = requete(33, [UInt8(i)]), r.count >= 14 else { return nil }
    return Pas(on: litBits7(r[1...3]), lvl: litBits7(r[4...8]), rat: litBits7(r[9...13]))
}
func ecritPas(_ i: Int, _ s: Pas) -> Bool {
    requete(33, [UInt8(i)] + bits7(s.on, 3) + bits7(s.lvl, 5) + bits7(s.rat, 5)) != nil
}

struct Sauvegarde: Codable { var version: String; var date: String; var len: Int?; var div: Int?; var swg: Int?; var kit: Int?; var bpm: Int?; var pas: [Pas] }
func sauver(_ chemin: URL) {
    let pas = (0..<nStep).compactMap(litPas)
    guard pas.count == nStep else { stop("Lecture incomplète de la batterie (\(pas.count)/\(nStep) pas) : rien n'a été modifié.") }
    let bpm = BPM.flatMap { requete(2, [1, UInt8($0.id)]) }.map { lit14($0[2...3]) }
    let s = Sauvegarde(version: version, date: ISO8601DateFormatter().string(from: Date()),
                       len: litParam(LEN), div: litParam(DIV), swg: litParam(SWG), kit: litParam(KIT), bpm: bpm, pas: pas)
    let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    try! FileManager.default.createDirectory(at: chemin.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! enc.encode(s).write(to: chemin)
    print("Sauvegarde de la batterie : \(chemin.path)")
}

// MARK: Commandes

let args = Array(CommandLine.arguments.dropFirst())
let horodatage = { () -> String in let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmmss"; return f.string(from: Date()) }()
let sauvegardeAuto = racine.appendingPathComponent("backups/sloop-batterie_\(horodatage).json")

switch args.first {
case "info":
    print("SLOOP \(version) · protocole \(proto) · \(nStep) pas · \(nEng) moteurs")
    for d in [LEN, DIV, SWG, KIT].compactMap({ $0 }) {
        print("  \(d.label) (id \(d.id)) : \(d.min)…\(d.max) = \(litParam(d) ?? -1)" + (d.valeurs.isEmpty ? "" : "  [\(d.valeurs.joined(separator: ", "))]"))
    }
    if let b = BPM { print("  tempo \(b.label) (global \(b.id)) : \(b.min)…\(b.max)") }

case "sauver":
    sauver(args.count > 1 ? URL(fileURLWithPath: args[1]) : sauvegardeAuto)

case "restaurer":
    guard args.count > 1, let d = try? Data(contentsOf: URL(fileURLWithPath: args[1])),
          let s = try? JSONDecoder().decode(Sauvegarde.self, from: d) else { stop("Fichier de sauvegarde illisible.") }
    for (i, pas) in s.pas.enumerated() where i < nStep { _ = ecritPas(i, pas) }
    if let v = s.len { ecritParam(LEN, v) }; if let v = s.div { ecritParam(DIV, v) }
    if let v = s.swg { ecritParam(SWG, v) }; if let v = s.kit { ecritParam(KIT, v) }
    if let v = s.bpm, let b = BPM { _ = requete(3, [1, UInt8(b.id)] + v14(v)) }
    print("Batterie restaurée depuis \(args[1]).")

case "envoyer":
    struct Rythme: Decodable { let id: String; let nom: String; let bpm: Int; let swing: Int; let kit: String; let pistes: [String: String] }
    struct Fichier: Decodable { let sons: [String]; let rythmes: [Rythme] }
    let f = try! JSONDecoder().decode(Fichier.self, from: Data(contentsOf: racine.appendingPathComponent("docs/data/rythmes.json")))
    guard args.count > 1, let r = f.rythmes.first(where: { $0.id == args[1] }) else {
        stop("Rythme inconnu. Choix : " + f.rythmes.map(\.id).joined(separator: ", "))
    }
    sauver(sauvegardeAuto)
    let niveau: [Character: UInt64] = ["x": 0, "g": 1, "s": 2, "h": 3, "2": 0, "3": 0, "4": 0]
    var pas = [Pas](repeating: Pas(on: 0, lvl: 0, rat: 0), count: nStep)
    for (son, motif) in r.pistes {
        guard let l = f.sons.firstIndex(of: son) else { stop("Son inconnu : \(son)") }
        for (i, c) in motif.enumerated() where c != "." {
            pas[i].on |= 1 << UInt64(l)
            pas[i].lvl |= (niveau[c] ?? 0) << UInt64(2 * l)
            pas[i].rat |= UInt64((c.wholeNumberValue ?? 1) - 1) << UInt64(2 * l)
        }
    }
    let ok = (0..<nStep).allSatisfy { ecritPas($0, pas[$0]) }
    guard ok else { stop("Écriture interrompue. Pour revenir en arrière : swift outils/sloop.swift restaurer \(sauvegardeAuto.path)") }
    ecritParam(LEN, 16)
    if let d = DIV, let i = d.valeurs.firstIndex(of: "1/16") { ecritParam(d, d.min + i) }
    if let d = SWG { ecritParam(d, max(d.min, min(d.max, r.swing))) }
    var kitMsg = "kit inchangé"
    if !r.kit.isEmpty, let d = KIT, let i = d.valeurs.firstIndex(where: { $0.uppercased() == r.kit.uppercased() }) {
        ecritParam(d, d.min + i); kitMsg = "kit \(d.valeurs[i])"
    } else if !r.kit.isEmpty { kitMsg = "kit \(r.kit) introuvable, kit inchangé" }
    var bpmMsg = "tempo inchangé"
    if let b = BPM {
        let v = b.max >= 1000 ? r.bpm * 10 : r.bpm
        if let rep = requete(3, [1, UInt8(b.id)] + v14(v)) { bpmMsg = "tempo \(lit14(rep[2...3]) / (b.max >= 1000 ? 10 : 1)) BPM" }
    }
    print("Envoyé : \(r.nom) sur la piste batterie (16 pas, \(kitMsg), \(bpmMsg), swing \(r.swing)).")
    print("Appuyez sur PLAY. Pour le garder : SAVE sur le FM-1.")

default:
    stop("Commandes : info · sauver [fichier] · envoyer <rythme> · restaurer <fichier>")
}

avantDeSortir?()
