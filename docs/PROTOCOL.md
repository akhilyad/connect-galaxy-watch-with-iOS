# Bluetooth protocol

The watch is a GATT server for the service below, and over the same paired link a GATT client of the iPhone's ANCS and AMS services. ANCS and AMS need no app on the iPhone: while pairing, the watch advertises an ANCS solicitation and its name, which lists it in the iPhone's Bluetooth settings. Later the watch reconnects to the paired iPhone itself.

Service `0b1f5c3a-7d2e-4a96-8c41-5e3a9d0f1a00`: Control `…1a01` (write), Data `…1a02` (notify), Status `…1a03` (read). All need an encrypted link. Integers are little-endian.

| Direction | Code | Payload |
|---|---|---|
| iPhone to watch | `0x01` LIST | `[chunk u16]` |
| iPhone to watch | `0x02` GET | `[nameLen u8][name][offset u32][length u32][chunk u16]` |
| iPhone to watch | `0x03` STATUS | `[chunk u16]` |
| iPhone to watch | `0x05` APPS | `[chunk u16]` |
| iPhone to watch | `0x06` CATALOG | `[chunk u16]` |
| iPhone to watch | `0x41` SYNCED | `[epoch seconds u32]` |
| iPhone to watch | `0x42` CONTACTS | `[flag u8]` + `name<TAB>number` lines |
| iPhone to watch | `0x43` ACK | `[flag u8]` + `day/file.csv,bytes` lines |
| iPhone to watch | `0x44` RULES | `[flag u8]` + `mute<TAB>bundle id` and `quiet<TAB>from<TAB>to` lines |
| iPhone to watch | `0x45` FIND | `[1 = start, 0 = stop]` |
| iPhone to watch | `0x46` RESTART ALERTS | none |
| iPhone to watch | `0x47` SET | `[request u16]` + `setting=number` |
| iPhone to watch | `0x48` OPEN | `[request u16]` + `package/activity` |
| iPhone to watch | `0x49` PHOTO | `[index u16]` + bytes, piece 0 starts over |
| iPhone to watch | `0x4A` PHOTO END | `[request u16][size u32][crc32 u32]`, size 0 removes the photo |
| watch to iPhone | `0x10` DATA | `[seq u16][bytes]` |
| watch to iPhone | `0x11` END | `[seq u16][total u32][crc32 u32]` |
| watch to iPhone | `0x12` LIST | `[seq u16]` + `day/file.csv,size` lines |
| watch to iPhone | `0x14` HINT | `[seq u16]`, every 10 minutes |
| watch to iPhone | `0x15` STATUS | `[seq u16]` + `key=value` lines |
| watch to iPhone | `0x17` APPS | `[seq u16]` + `bundle id<TAB>name` lines |
| watch to iPhone | `0x18` CATALOG | `[seq u16]` + `kind<TAB>id<TAB>name` lines; kinds `app`, `tile`, `face`, `current` |
| watch to iPhone | `0x19` RESULT | `[seq u16][request u16][outcome u8]` + the value the watch has now, as text |
| watch to iPhone | `0x1F` ERROR | `[seq u16][text]` |

Flag bit 0 starts a list and bit 1 ends it. Pieces break between lines.

The Status characteristic reads `watchlink/4`. The codes `0x49` and `0x4A` and the settings `face` and `tile` need version 4. The codes `0x06`, `0x47` and `0x48` need version 3. The codes `0x03`, `0x05`, `0x44`, `0x45` and `0x46` need version 2, and older watches ignore them. LIST, STATUS, APPS, CATALOG and GET answers all end with END. They carry no request number, so the iPhone asks one thing at a time.

Quiet hours are minutes from midnight on the watch's clock. RULES replaces everything sent before. STATUS reports `rulesum`, the CRC-32 of the rules the watch holds, so the iPhone can send them again when they differ.

STATUS also has a line `c.<setting>=value,min,max,allowed` for each quick setting: `media`, `ring`, `alert` (volumes), `dnd`, `auto` (automatic brightness, which setting `bright` turns off), `bright`, `always`, `tilt`, `touch`. The value is `-` when the watch won't tell. SET writes one and answers with RESULT after reading the setting back. Outcomes: `0` done, `1` not allowed, `2` unknown, `3` the watch kept another value, `4` (OPEN only) a notification asks the wearer to open the app. The iPhone keeps a change until a RESULT with its request number arrives, tries twice, and drops changes older than 12 hours.

Two more settings use the same messages. `face` is Onyx's own watch face: face * 5 + colour, faces `clear`, `stack`, `classic`, `photo` and colours `mint`, `sky`, `coral`, `gold`, `lilac`. Its RESULT can also be `4`, a notification asks the wearer to allow it, or `6`, only the wearer can choose it by touching and holding the watch face. STATUS says how it stands in `facestate`: `none`, `showing`, `installed` or `asking`. `tile` is what the Onyx tile shows, a bit each for steps, heart rate, battery, song and link, of which the first three set are drawn. `tileadded` is 1 while the tile is on the watch.

STATUS reports `photosum`, the CRC-32 of the photo for the photo face, or 0. The iPhone sends its photo when they differ.

The volume, screen and quiet settings: all but the volumes need a permission the owner gives: notification policy access for `dnd`, WRITE_SETTINGS for `bright`, WRITE_SECURE_SETTINGS for the rest.

Files are `yyyyMMdd/hr.csv` (`ms,bpm`) and `yyyyMMdd/steps.csv` (`startMs,endMs,count`), named by the day they were written. They only grow. The watch deletes a past day's file once the iPhone has confirmed every byte, or after 14 days.

`yyyyMMdd/events.csv` (`ms,kind,outcome`) notes what happened to each alert and call. Both are fixed words, never text from the iPhone. Kinds: `call`, `missed`, `message`, `alert`, `audio`, `alerts`, `battery`. Outcomes include `shown`, `quiet`, `muted`, `blocked` (the watch may not show alerts), `phoneapp` (the watch's own Phone app took the call), `up`, `down` and `stale`.
