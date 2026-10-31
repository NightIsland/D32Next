# D32Next — emails drafted in the project chat

Drafts made with the message tool, kept here because the chat archive only
records them as one line. Sent by the user from his own mail.

## 1. To Ciaran Anscomb, 31 Oct 2026 (sent as drafted) — chat turn 249

**Subject:** XRoar 1.12.1: a CUE crash, PAL crystal rates, and some notes from an FPGA port

Hi Ciaran,

I've been building a cycle-exact Dragon 32/64 (and later CoCo 1/2) core for the ZX Spectrum Next, using XRoar 1.12.1 as the reference: the SAM, VDG, PIA, WD2797, tape and 6809 are checked against an instrumented XRoar, bus cycle by bus cycle. It'll be released under GPLv3. Doing that has meant reading XRoar very closely, so I wanted to pass back what we found. Thank you for XRoar; this project wouldn't be possible without it.

1. A crash on some CUE tapes
A .CAS whose CUE trailer is valid but has no playable entry (e.g. only a TIMING chunk) crashes 1.12.1. In tape_cas.c, cas_pulse_in() (around line 678) reads entry->time through cas->cue.entry before cue_next() has had a chance to return -1, and the entry is NULL in that case. We treat such a file as an empty tape (end of tape straight away). I can send a small test file.

2. Real crystal frequencies on PAL machines
EVENT_TICK_RATE is 14.31818 MHz for every machine. The PAL machines run slower:
- PAL Dragon 32/64: 14.218 MHz, so 49.96 Hz rather than about 50.29 Hz.
- PAL CoCo 2: on my board the main crystal (X1, next to the SN74LS785) is marked 14.237534 MHz, giving 50.04 Hz. There's a separate 4.433618 MHz subcarrier crystal (X2), and the padding and video timing appear to be done by a Hitachi HD61J204P marked "TCC1000". I can send the board photo.
Since everything runs off the one tick, a per-machine tick rate would make frame rate, sound pitch and real-time speed exact without changing anything cycle-wise.

3. MC6847 font confirmed against the silicon
We compared font-6847.c with the decap photo of the MC6847 mask ROM on Wikipedia's 6847 page: 2205 bits (characters 1-63), 0 mismatches, and the @ shown in the photo's legend matches too. Nothing to change, just a nice confirmation.

4. Things we noticed in the code but haven't confirmed on hardware
We reproduced all of these exactly, so this is only in case they're useful:
- mc6821.c, mc6821_set_cx1(): the "Read/Write Strobe with Cx1 Restore" branch tests (CR & 0x38) == 0x28, i.e. CR[5:3] = 101. From the datasheet, I read that as the E-restore mode, with Cx1 restore being 100.
- In the same function, with IRQ1 disabled, irq is set from control_register & 0x40. As far as we can tell that is always 0, so it can clear an IRQ already raised by Cx2.
- mc6821_reset() doesn't clear the CR bit 7/6 flags or any pending IRQ/strobe/restore events. A queued IRQ delay event also still raises irq after a PR read or CR write has disabled it.
- The batched VDG fetch: at the fast rate (R1=1), fetches can see the CPU's Zrow/Zcol at catch-up time rather than at the fetch's own tick, and writes to R (FFD6-D9) don't call vdg_update(), so fetches still pending see the new R. It only affects the picture with R1 or mid-line R writes.
- Dragon 64 with pal_hs_inhibit: the padding "HS rise" calls into the PIA with an unchanged level. It's harmless except right after mc6821_reset().
We hope to check the PIA and padding ones on real machines with a logic analyser, and I'll let you know what we find.

5. Tools
Our headless tracing patches (bus trace, event trace, frame dumps, scripted keypresses) and the lockstep tests that run XRoar's own mc6883.c, mc6847.c and mc6821.c alongside the RTL might be useful for XRoar regression testing. They're GPL, and you'd be welcome to them.

All the best,
Ian Wellock

## 2. To Ciaran Anscomb, 31 Oct 2026 — correction (sent with a Dragon 200 line added by the user) — chat turns 259-262

**Subject:** Re: XRoar 1.12.1 notes - correction on Dragon crystals

Hi Ciaran,

A correction to point 2 of my last email. I said PAL Dragon 32s and 64s both run from 14.218 MHz. Having opened my machines, your hardware page is right:

- My PAL Dragon 32 ("Side 2 Issue 2" board, 1982) has a 14.31818 MHz main crystal (TEC), next to a separate 4.4336 MHz subcarrier crystal.
- My PAL Dragon 64 (P/N CD41505, Issue 3, 1983) has a 14.218 MHz main crystal.
- My PAL CoCo 2 has 14.237534 MHz, as I said before.

[Line added by the user before sending, as suggested: "My Dragon 200 is on the same CD41505 Issue 3 board as the 64, also with a 14.218 MHz crystal."]

So XRoar's single 14.31818 MHz tick is exactly right for the Dragon 32. Only the 14.218 Dragon 64s and the PAL CoCo would gain from a per-machine rate. I can send photos of all three boards if they'd be useful. I'll also try to check a Dragon 200, to see whether it kept the 14.218 crystal.

Sorry for the confusion.

All the best,
Ian

(Exact final wording of the sent correction is in the user's mail; the drafted
text is above.)

## Attachments prepared

- `D32Next/xroar-contrib/xroar-cue-crash.zip` (Mac): test tape, one-line patch for
  cas_pulse_in, readme. Not yet sent (to send when Ciaran replies).
