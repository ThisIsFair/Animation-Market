# Emote playback checks

Run `texlua tests/emotes.lua` or `lua tests/emotes.lua` (Lua 5.3+) from the repo root.
The fake clock and tracks check player state and cleanup. They cannot verify Roblox replication.

## Live check with two clients

Use an R15 character in an experience with a server-created Animator under the Humanoid
and an animation the experience can load. Keep a second player in view of the first.

1. On the first client, open **Emotes → Clip ID → Inspect rig**. Record the report.
   Without LoadAnimation the player cannot start an owned track. Without Clone it
   needs an existing Animation with the requested clip ID on the character,
   on an existing Animator track, or in a shared Emotes, Animations or StanceEmotes
   folder in ReplicatedStorage. Inspect reports method presence, not successful playback.
2. Play a looping dance. Verify the second client sees the same dance. Press Stop
   without walking. Both characters' views should return to the original idle.
   Wait through another loop to check that the dance stays stopped.
3. Repeat with movement and a jump. With the menu open, move the pointer off the
   window so Roblox receives movement input. Check walking, jumping and idle on
   both clients. Neither client should see a dip or frozen pose.
4. Switch rapidly between two clips, then stop immediately. Check that neither
   clip returns. Let a short wave finish naturally and start a dance again.
5. Try an unavailable clip and then a permitted clip. Check that the first request
   reports a failure and that the next plays without resetting the character.
6. Reload Stance during playback. Confirm that the old animation stops for both
   players and the new player can start and stop another clip.

For a discrepancy record the clip ID, Inspect rig report, local status, and what the
second player saw before and after Stop. A local status alone cannot confirm replication.
