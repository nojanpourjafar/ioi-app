# IOI: look, flow and copy

## Summary
- Name **IOI**. Icon `icon.svg`: the day line, one ring touching one orange dot of nearly the same size.
- Personality: **calm, upright, brave**. Dark only. Cool near-black, one accent: flare orange #FF7A45. A switch that is on is flare too: its knob is always white, and on grey it reads as off.
- Signature: the **day line** (04:00 to 04:00): ring = IOI, filled = approached, dotted = added late. Same mark on Today, recap, feed, watch, icon.
- Type: Sofia Sans Extra Condensed 300/700 (bundled, OFL, `fonts/`) for figures and headings; SF for text. Sizes 13/17/28/44/96/160.
- Recap is the star: the day plays as a short film and ends on a poster. Pure function of time.
- Heart-rate screens live only in `heartrate.html` (not part of the store version). Selfies never upload: none in feed or exports.
- Mockups: `index.html`; renders in `shots/`; tokens in `theme.css`.

## Point of view
A film's time code over your own day. The number and the time are the proof; nobody else appears.
**Not like:** pickup apps (red/black/gold, "game", streak pressure), Latent's gold serif on warm black, purple glow dashboards, medical heart monitors, feeds with comments.

## Tokens (`theme.css`)
| Token | Value | Contrast on base / surface |
|---|---|---|
| base | #0D1012 | |
| surface | #171C1F | |
| ink | #ECF1F0 | 16.7 / 15.1 |
| muted | #ADB8BD | 9.4 / 8.5 |
| accent | #FF7A45 | 7.4 / 6.6; base text on accent 7.4 |
| danger (errors and delete only) | #FF9C9C | 9.5 / 8.6 |
| line (control edges) | #5E686E | 3.4 / 3.0 (UI needs 3) |
Row dividers #232A2E are decoration only. Watch background is pure black.
- Radius: 12 buttons/fields/sheets, 4 photos. No shadows. Borders only on controls.
- Spacing: 4 8 12 16 24 32 48 64. Screen margin 24, watch 12. Touch targets 44 min, primary 56.

## Type
| Style | Face | Size | SwiftUI `relativeTo` |
|---|---|---|---|
| hero (recap, log time) | Display 700 | 160 | .largeTitle |
| number | Display 700 (300 for zero/quiet) | 96 (watch 64) | .largeTitle |
| head | Display 700 | 44 | .title |
| title | Display 700 | 28 | .title2 |
| body | SF 400, buttons 700 | 17 | .body |
| caption | SF 400 | 13 | .footnote |
- Fonts: **Sofia Sans Extra Condensed** = upright (tall film-credit figures that stay large on a watch). **SF** = calm (native, Dynamic Type free).
- Use `.custom("SofiaSansExtraCondensed-Bold"/"-Light", size:, relativeTo:)` on both targets; add the OFL text to Acknowledgements. Figures `.monospacedDigit()`, except a large one standing alone (the done screen's time), where equal widths leave gaps.
- Large text: hero and number cap at 1.3x; rows wrap to two lines; screens scroll; buttons grow in height.
- Why not a system serif with SF Mono: serif numerals on warm black are Latent's signature.

## Flow
1. Onboarding: intro → birth date, neutral (under 14: stop; iOS Declared Age Range wins if shared) → consent, unticked → email → code → display name (+ heart-rate opt-in where that feature is enabled).
2. Watch tap → saved (+1) → one phone notification → Approached? → (yes) contact? → (yes) Instagram/number → selfie → done; (no) done.
3. Every step has Skip, styled as a full button. Unfinished entries show **Finish** on Today.
4. Today → Recap → **Post to friends** or Share (Share alone with no friends to post to). From Monday to Wednesday, an empty Today can offer last week instead of yesterday. Friends → react → Board.
Tabs: Today, Friends, Board, You.

## Components
- Button: primary = ink fill; **accent fill only for logging, "Yes, I did" and the recap's approach frames**; secondary = line border (Play on a feed card too); text = muted, or ink when small and beside other text.
- Day line: 2 px line, 16 px marks, 3 px stroke. Shape carries meaning, never colour alone. VoiceOver: one element, "Today: 3 IOIs, 1 approach. 12:05, 18:40 approached, 21:14."
- List rows, not cards; 56 min, hairline between. One surface box only for a notice.
- Reactions: 4 emoji (👏 🔥 🤝 💪), one per recap. Emoji allowed here only: it is the friend's expression, not an icon. Each has a VoiceOver name (Clap, Fire, Respect, Strong).
- Selfie placeholder in mockups stands for the user's own photo.

## Screen layout
- Back is a chevron at top left. Close is at top right on the logging and follow-up screens, and a quiet button at the bottom of a sheet. A tab is headed with its own name (Today shows the app's).
- An empty list says so in muted text under the line that explains what it holds.
- The answers and the main action sit at the bottom, in thumb reach. **Today** always pins Log an IOI, with Add an earlier one at the end of the list; Play your day sits above the list, and only the newest unfinished row has a bordered Finish. Older ones sit under "Still to finish".
- **Watch with nothing to log** (first launch, signed out, under age): the name in head (44) over the sentence.
- **Questions** (Did you approach?, contact?): the entry's time (96) and its day line at the top, the question and its sentence directly above the answers. A small phone (under 715 pt) drops the line and keeps the time. At accessibility sizes, and on a small phone's contact question with a rating, only the progress header stays above, with the time in it.
- **Board:** rank in title (28) muted, points in head (44), with the word "points" after them when rows stack for large text. Segments underline sits on the divider.
- Screens about the account (a deletion not confirmed, a save that failed) say it in the one notice box, with the way out under it. Nothing that failed to save is called logged.
- An entry's own page shows its day line under the time, with that mark picked out.
- Every day line is at least 44 pt tall, and nothing is called empty before it has loaded.

## Expected and actual
- On an entry logged in the last 10 minutes and not yet answered: "Haven't gone over? How awkward would it be?", 1 to 5. On the entry's own page, so nothing stands between logging and "Did you approach?". No guess is taken later: after the fact it is mostly memory.
- "How awkward was it?" sits on the contact question, only where there is a guess. Neither is a step or makes an entry unfinished.
- The result is one row on You, under Only on your devices, from 5 approaches with both answers: "Expected 3.8, was 2.4", then "Average awkwardness out of 5, over 5 approaches you guessed first". Shown as it is, better or worse. No advice, points or progress count.
- Kept on this iPhone, out of backups, erased with the entry or account.

## Recap
Prototype: `recap.html` (`?case=1|1i|3|10|quiet`, `?t=` freezes, `?rm` reduces motion).

**Why it looks like this.** The night is one camera move along the day line: wide, push in, travel mark to mark, pull back. An IOI is a quiet ring in the dark. An approach floods the frame orange and says "Said hello". The end is a poster: orange when there was an approach, off-white when there was not. Both are full-strength; a day without approaches never shows a zero or mentions approaches.

**Rules**
- `frame(t, day, exporting, reduceMotion)`: shapes, gradients, Text and images only. No timers, implicit animation or UIKit. The player and the export call the same function. Only the export has a line saying what IOI is, on its end card: y 570 on a day, with the noun and points line 24 higher than in the app; y 574 on a week.
- Canvas 393 x 699 points (9:16). In the app, scale to width, place it 44 pt down, and run the background and flood to all screen edges. Export scales the canvas to 1080 x 1920, with the tune.
- While playing: nothing on screen but the frame. Tap skips to the end card; swipe down or the VoiceOver escape closes. Post to friends, Replay, Share and Close fade in 0.4 s after the end card settles (0.25 s), bottom inset 32; on a lit card the primary is base fill, the others base outline.
- Own selfie: in-app player only, 120 x 150 at (136, 352), with the approach words. **Export and posted recap carry no selfie, contact or heart-rate mark.** Still image = last frame.
- Canvas type is fixed artwork (no Dynamic Type). VoiceOver reads one summary: "Recap: 3 IOIs, 2 approaches, 9 points."
- Feed never autoplays and ends at the last recap; no reaction tallies.

**Easing.** `out(p) = 1-(1-p)^3`; `io(p) = p<.5 ? 4p^3 : 1-(-2p+2)^3/2`; `pop(p) = p + .18 sin(pi p)`. All p clamped 0...1.

**Time** (seconds). Entries sorted from 04:00; `u` = hours since 04:00.
- Weight: IOI 1, approach 1.5. `unit = min(1.8, max(1, 8.4 / sum of weights))`; beat length `d = unit x weight`.
- Intro 1.6, beats, pull-back 1.2, then hold `max(2.8, 8 - settled)`. Totals: 1 entry 8.0-8.3; 3 entries about 12-13; 10 entries 15.6-20.6.
- In each beat: travel `min(.5, .35d)` (io), then the mark lands.

**Camera.** Mark x = `196 + (u - centre) x pxPerHour`. Wide: centre 12, 14.4 px/h. Near: 120 px/h.
| When | What | Duration, easing |
|---|---|---|
| 0 | date (28, y 190) and "Your day" (128, y 232) already on screen; line at y 470, drawn left to right | .7 out |
| .7 | push in to near, centred 1.5 h before the first mark (zoom interpolated geometrically); "Your day" scales to 1.08 | .9 io |
| 1.25 | title fades out | .35 out |
| travel | camera to the mark, line to the beat's height, clock sweeps | io |
| IOI lands | ring 18→96 (pop, .35); ripple 96→226 fades (.7, out); label fades in and rises 14 (.3, out) | |
| IOI layout | odd beats: line y 470, clock 160 at y 176, label 56 at y 328. Even: line y 250, clock y 356, label y 508. Clock opacity 0→1 over the second half of travel (all of it for the first mark) | |
| approach | line y 560; orange circle from (196, 560), radius 0→900 (.35, out). On it, in base: clock 176 at y 96, "Said hello" 88 at y 268, filled mark 96 | |
| next beat is IOI | circle shrinks back to the old mark | .25 io |
| next beat is approach | stays orange, only the words change (no flashing) | |
| pull-back | to wide, line to y 610, marks settle into their spaced places | .7 io |
| pull | the last beat's clock and words fade out | .3 linear |
| pull + .2 | numeral 460 at y 66, scale 1.14→1; "IOI" and handle · date at y 32-40 | .7 out |
| pull + .3 | light or orange circle from the line, radius 0→900, if not already orange | .45 io |
| pull + .4 | noun 96 at y 450 | .4 out |
| pull + .6 | "3 IOIs · 9 points" 28 at y 556 ("3 points" with no approaches) | .4 out |

**Build.** A second line at y 668 (14 pt marks) collects the night. A radial light (420 x 360, ink) sits behind the line, opacity `.05 + .13 x landed/total`.
**Spaced marks** (bottom line and end card): wide x, then push each at least 20 px after the previous, then pull back inside 369.
**Added late:** dotted mark, label "IOI, added late".

**Last week.** Friends, "Play last week" (Monday to Sunday, 04:00 to 04:00; nothing offered when empty). One line for each person with a mark in the week, me first and then by name, never by count; alone, my seven days. Rows arrive one at a time (past seven the list moves up), then settle under the group totals. No points, no ranking. The shared file is always my own seven days: no friend's name, mark or total.

**Sound.** Made in code, no sound files. As each mark lands, one soft note from C major pentatonic, higher the later in the day (ten steps from 04:00), so a day always sounds the same; an approach is a chord. One C chord resolves on the end card. Ambient audio session: the Ring/Silent switch silences it and other apps' music keeps playing. A tap to skip plays the closing chord; nothing plays over VoiceOver on opening. The saved video carries the same tune; last week's replay is silent.

**Quiet night.** A past day with nothing on it, reached by the same "Play yesterday" button, once there is an earlier entry. One dark still card: the date, "A quiet one.", and the seven days before as marks on one line, spaced like the end card's (closer past 17, so all stay on it). Only Close. No count, streak, praise, push, post, share or notification.

**Reduce Motion.** Opens on the end card with buttons. Replay uses the same timeline with every movement snapped to its end and a .2 s cross-fade per beat (none between consecutive approaches).

## Motion and haptics
Motion only explains change: the recap, a new mark landing, steps pushing forward, numbers rolling when they change, a short cross-fade between tabs and onboarding steps. All of it is off with Reduce Motion.
| Moment | Haptic |
|---|---|
| Logged (watch / phone) | `.success` / impact medium |
| "Catch an IOI?" | `WKHapticType.notification`, once |
| Done screen: the new mark lands (32 pt, one ripple), then the points count up | impact light; approach medium |
| Recap mark lands | impact light; approach medium (player only) |
| Undo, delete | click / impact light |
| Reaction | selection |
| Error | `.failure` / notification error |
Complication: one tap logs, with no counts. accessoryCircular = ring in ink; inline = "Log an IOI".

## Copy
The listing, store images and site sound like a small startup that doesn't take itself too seriously: down to earth, a bit self-aware, kind. Jokes are about the user's nerves, never the other person. Legal pages and safety text stay plain.

Short, plain, sentence case, second person. Name the next action on buttons. Never describe or guess about the other person. A no is normal. No urgency, no streak warnings, no "they like you", no medical words.
Fixed strings: "Did you approach?", "Did you get their contact?", "Stays on this iPhone", "Just you in the frame.", "Catch an IOI?", "This invite can't be used.", "Already logged", "That's plenty for today", "Your day", "Said hello", "A no is a normal answer. Leave it there."

## Reference table
| Ref | Decision | Measured (ref) | Ours | Mock location |
|---|---|---|---|---|
| R1 Latent | dark mood | base about rgb(14,13,12), text rgb(247,243,234) | cool #0D1012 / #ECF1F0 | all |
| R1 | one huge figure | h1 89 px against small text | 96/160 vs 17 | home, log, recap, board |
| R1 | type pairing | Gambarino serif + system + Commit Mono | condensed sans + SF, no mono | theme |
| R1 | accent | gold rgb(232,201,95) | orange #FF7A45, on purpose different | theme |
| R1 | proof = time on the record | "26m 46s / SEP 7 · 8:12 AM" | time as headline | log 3a, recap |
| R1 | radius | 16/12 px | 12/4 | theme |
| own | spacing scale | | 4-64 | theme |
| own | column | | 393 pt phone, 24 margin | all |
| own | weight pair | | 300 + 700 | theme |
| own | nav | | 4 text tabs | home |
| R2 Retro | friends only, weekly, works solo | site headline "Your friends, week to week" | feed shows posted recaps; recap needs no friends | feed, recap |
| R3 BeReal | live proof, visible "late" | | dotted mark, front camera | log 3b, followup 4d |
| R4 Strava | week/all-time, both raw counts, one-tap reaction | | same, no public segments | leaderboard, feed |
| R5 Wrapped | beats then a shareable still | | timed beats then a poster end card | recap 5a/5b |
| R6 Streaks | huge one-press target | | watch button fills the face | watch W1 |
| R7 HeartWatch | say readings can be missed | | "some are missed", no bpm | heartrate H1, H6 |
References: R1 Latent, R2 Retro, R3 BeReal, R4 Strava, R5 Spotify Wrapped, R6 Streaks, R7 HeartWatch.

## Checks
- One accent. Gradient used only as the recap's light; no purple, glow, blur, shadow, card grid, eyebrow labels, emoji icons or filler copy. Empty and error states present.
- Deliberate exceptions: dark theme, emoji reactions (above), `›` on settings rows (iOS convention).
- Recap on lit frames: base on accent 7.4, base on ink 16.7. On the dark frame at its brightest light: ink 10+, muted 4.7+.
- Not yet checked: large Dynamic Type and VoiceOver on a built app, watch sizes below 45 mm.
