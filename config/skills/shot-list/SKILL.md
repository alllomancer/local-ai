---
name: shot-list
description: Break a video idea or script into a numbered shot list of short clips, with continuity notes so separate generations match. Use when the idea is longer than one clip.
---
# Shot list

1. Ask for the total length, the story in one or two sentences, and the aspect ratio.
2. Split into shots of 3-10 seconds, one action each. For each: number, duration, shot size and
   camera move, what happens, and the transition into the next shot (cut, match cut, fade).
3. **Continuity block** repeated verbatim at the start of every shot's prompt so generations match:
   the subject's fixed description (age, clothing, colours), the location, time of day, lighting
   and style. Models do not remember the previous clip.
4. Mark which shots need a reference image or a first/last frame to stay consistent.
5. Then write each shot with the `video-prompt` skill's labelled format and run
   `localcode promptcheck` on each.

Output: a table `# | seconds | shot | action | transition`, the continuity block, then the prompts.
