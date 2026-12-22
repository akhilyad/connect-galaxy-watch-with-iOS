# Bluetooth protocol

The watch is a GATT server for the service below, and over the same paired link a GATT client of the iPhone's ANCS and AMS services. ANCS and AMS need no app on the iPhone: while pairing, the watch advertises an ANCS solicitation and its name, which lists it in the iPhone's Bluetooth settings. Later the watch reconnects to the paired iPhone itself.

Service `0b1f5c3a-7d2e-4a96-8c41-5e3a9d0f1a00`: Control `…1a01` (write), Data `…1a02` (notify), Status `…1a03` (read). All need an encrypted link. Integers are little-endian.

| Direction | Code | Payload |
|---|---|---|
| iPhone to watch | `0x01` LIST | `[chunk u16]` |
| iPhone to watch | `0x02` GET | `[nameLen u8][name][offset u32][length u32][chunk u16]` |
| iPhone to watch | `0x41` SYNCED | `[epoch seconds u32]` |
| iPhone to watch | `0x42` CONTACTS | `[flag u8]` + `name<TAB>number` lines |
| iPhone to watch | `0x43` ACK | `[flag u8]` + `day/file.csv,bytes` lines |
| watch to iPhone | `0x10` DATA | `[seq u16][bytes]` |
| watch to iPhone | `0x11` END | `[seq u16][total u32][crc32 u32]` |
| watch to iPhone | `0x12` LIST | `[seq u16]` + `day/file.csv,size` lines |
| watch to iPhone | `0x14` HINT | `[seq u16]`, every 10 minutes |
| watch to iPhone | `0x1F` ERROR | `[seq u16][text]` |

Flag bit 0 starts a list and bit 1 ends it. Pieces break between lines.

Files are `yyyyMMdd/hr.csv` (`ms,bpm`) and `yyyyMMdd/steps.csv` (`startMs,endMs,count`), named by the day they were written. They only grow. The watch deletes a past day's file once the iPhone has confirmed every byte, or after 14 days.
