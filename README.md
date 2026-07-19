# 🎮 CHAINDROP

**Drop · Merge · Chain** — ein Neon-Merge-Puzzle, gebaut nach der Erfolgsformel
der größten Werbe-Umsatz-Hits und optimiert für virale Kurzvideos.

Gebaut in **Flutter** → ein Code, alle Plattformen (iOS, Android, Web, Desktop).

---

## 1. Analyse: Warum simple Spiele wie Block Blast süchtig machen & Geld drucken

Ich habe die erfolgreichsten „simplen" Werbe-Umsatz-Spiele der letzten Jahre
analysiert — **Block Blast, 2048, Suika/Watermelon Game, Helix Jump, Color
Switch, Flappy Bird**. Sie teilen ein sehr präzises Set an Suchtmechaniken:

| Prinzip | Was es psychologisch auslöst |
|---|---|
| **3-Sekunden-Regel** | Man versteht das Spiel ohne Tutorial. Keine Einstiegshürde. |
| **„Nur noch eine Runde"-Loop** | Sehr kurze Runden + Instant-Restart → kein natürlicher Stopp-Punkt. |
| **Variable Belohnung** | Zufall + Skill (wie ein Spielautomat) → Dopamin bei *jedem* Zug. |
| **Ketten-Reaktionen / Combos** | Eine Aktion löst eine Kaskade aus = großer Dopamin-Spike. Der „Money Shot". |
| **„Juice" (Game Feel)** | Partikel, Screen-Shake, Glow, Haptik, Sound → simple Aktionen fühlen sich fett an. |
| **Near-Miss-Effekt** | „Fast geschafft!" → sofort nochmal. Der stärkste Retention-Trigger. |
| **Highscore-Jagd** | Persönlicher Rekord + Vergleich mit Freunden = endlose Motivation. |
| **Verlustangst** | Man will die aufgebaute Combo/den Streak nicht verlieren. |
| **Easy to learn, hard to master** | Simple Regel, aber tiefe Optimierung → Skill-Ceiling hält Profis. |

### Warum sie über Video viral gehen

- **„Oddly satisfying":** Befriedigende Kaskaden wirken wie ASMR fürs Auge.
- **5-Sekunden-Verständlichkeit:** Aus einem kurzen Clip sofort begreifbar.
- **Der „Wow"-Moment:** Die große Combo, die man teilen/nachmachen/reagieren will.
- **Rage-Fails** sind genauso teilbar wie Rekorde.

---

## 2. Das Konzept: CHAINDROP (eine neue Kombination)

Die meisten Merge-Hits sind entweder reines Grid-Placement (Block Blast) oder
reines Paar-Merging (2048) oder Physik-Merging (Suika). **CHAINDROP kombiniert
drei bewährte Genres zu einer Mechanik, die es als Hit so noch nicht gibt:**

> **Tetris-Fallsteuerung + 2048-Merging + Match-3-Kaskaden**

**Regeln (in einem Satz erklärbar):**
1. Tippe eine Spalte → ein Neon-Block fällt hinein.
2. Berühren sich **3+ gleiche Farben**, verschmelzen sie zur **nächsten Stufe**.
3. Merges können neue Merges auslösen → **Ketten-Combos** mit Multiplikator.
4. Ziel: Erreiche die **goldene Stufe 8 ★** und jage den Highscore.
5. **Rainbow-Blöcke ★** sind Wildcards, die zu jeder Farbe passen.

**Warum das der virale Kern ist:** Die Combo-Kaskade ist der perfekte
5-Sekunden-Clip — bunt, explosiv, befriedigend, und der Zuschauer denkt sofort
„das kann ich besser". Jede Runde ist kurz, der Restart ist ein Tap.

### Die eingebauten Sucht-Hebel im Code

- **Juice-Stack:** Partikel-Bursts, Screen-Shake (skaliert mit Combo), Merge-Flash,
  Neon-Glow, schwebende Score-Popups, große „COMBO x3!"-Einblendung, Haptik.
- **Variable Belohnung:** Gewichteter Spawn + seltene Rainbow-Wildcard.
- **Aspirationales Ziel:** Hohe Stufen bekommt man *nie* geschenkt — nur durch
  Merges. Stufe 8 ist das Statussymbol.
- **Near-Miss-Spannung:** Das Brett füllt sich sichtbar → „gleich vorbei"-Gefühl.
- **Highscore-Persistenz** (lokal gespeichert) + Rekord-Feier.

---

## 3. Virale Go-to-Market-Strategie (Video-first)

Damit „jeder es spielen will", ist das Spiel bewusst so gebaut, dass es
clip-tauglich ist. Empfohlener Content-Plan:

1. **Der Satisfying-Clip:** 8–12 Sek., stumm-tauglich, eine Riesen-Combo als
   Höhepunkt. Hook in den ersten 0,5 Sek. (Screen bebt, Zahlen explodieren).
2. **Der Challenge-Clip:** „Schaffst du Stufe 8?" → Duett/Stitch-Format, lädt
   zum Nachmachen ein.
3. **Der Rage/Fail-Clip:** knapp verloren → „nur noch eine Runde".
4. **Web-Build zuerst ausliefern:** `flutter build web` → ein Link, der auf
   *jedem* Gerät sofort startet (keine Store-Hürde). Der Link steht im Video/Bio.
5. **Store-Builds** (Android/iOS) für Retention + Ad-Monetarisierung nachschieben.

---

## 4. Projektstruktur

```
lib/
  main.dart                 App-Einstieg, Portrait-Lock, Theme
  game/
    models.dart             Grid-Konstanten, Neon-Palette, Cell, Events
    game_state.dart         Reine Spiellogik (Merge, Gravitation, Kaskaden)
  ui/
    game_page.dart          Game-Loop, Steuerung, HUD, Menü/Game-Over
    board_painter.dart      Canvas-Rendering (Neon-Blöcke, Ghost, Partikel)
    fx.dart                 Partikel- & Score-Popup-System
test/
  game_state_test.dart      Unit-Tests der Kernlogik
```

Die Spiellogik ist **komplett von der UI getrennt** und ohne Flutter-Imports —
daher voll unit-testbar (`test/game_state_test.dart`).

---

## 5. Bauen & Ausliefern

Voraussetzung: [Flutter SDK](https://docs.flutter.dev/get-started/install)
(Stable, Dart ≥ 3.0).

```bash
# 1. Plattform-Gerüst erzeugen (android/ios/web/desktop).
#    Überschreibt lib/, pubspec.yaml, README.md NICHT — ergänzt nur fehlende Dateien.
flutter create .

# 2. Abhängigkeiten holen
flutter pub get

# 3. Tests laufen lassen
flutter test

# 4a. Sofort im Browser starten (schnellster Weg zum viralen Link)
flutter run -d chrome
flutter build web --release        # -> build/web/  hosten (Netlify, Pages, ...)

# 4b. Mobile
flutter run                        # angeschlossenes Gerät / Emulator
flutter build apk --release        # Android
flutter build ios --release        # iOS (macOS + Xcode nötig)
```

> **Hinweis:** Dieses Repo enthält den plattformunabhängigen Kern (`lib/`,
> `pubspec.yaml`, Tests). Die plattformspezifischen Ordner erzeugst du lokal
> einmalig mit `flutter create .`. So bleibt das Repo schlank und portabel.

---

## 6. Steuerung

- **Antippen/Ziehen** einer Spalte zeigt die Ziel-Vorschau (Ghost).
- **Loslassen** lässt den Block fallen.
- Baue Stapel gleicher Farben, plane Kaskaden, jage die goldene **Stufe 8 ★**.

Viel Spaß — und teile deinen Highscore. 🚀
