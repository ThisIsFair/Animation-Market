# Emote playback checks

Run `texlua tests/emotes.lua` and `texlua tests/emote_ui.lua` from the repository root.
Both suites also run with Lua 5.3+. They use a simulated clock, character and UI.
They cannot establish what another player sees.

## Matcha compatibility

The adapter registers through `_G.StanceEmoteEngine`. Matcha discards top-level
returns from downloaded chunks. Timers use `tick()` and `task.wait` inside
`task.spawn`. No new Roblox instance is required.

In **Emotes → Clip ID**, select **Inspect rig**. Custom clips need the character's
existing Animator, a matching Animation or a cloneable template, and a track
that exposes Play, Stop, IsPlaying and Length. The Matcha reference does not
guarantee these capabilities. If LoadAnimation is missing, Play is disabled.
Catalog search, Copy ID, and standard /e commands remain available.
Roblox handles standard commands submitted through chat. Move to end them.

## Two-player check

1. Use an R15 character with a server-created Animator and an allowed looping
   clip. Note the normal idle on both clients before starting playback.
2. Start the clip. Confirm that neither view shows a ground dip or a frozen
   character. Press Stop while standing still. Watch both clients for at least
   one full loop. Confirm that normal idle, walking and jumping still work.
3. Repeat with a brief step, jump, rapid clip switches, and Stop while loading.
   Verify the old clip never returns on either client. Try an invalid clip
   followed by a valid one without resetting.
4. Reload during playback and let another loop reach the 35-second limit.
   Verify both clients return to normal and the original pack remains selected.
5. If the views disagree, record the clip ID, Inspect rig result, local status,
   and what each client saw. Local track status cannot confirm replication.
