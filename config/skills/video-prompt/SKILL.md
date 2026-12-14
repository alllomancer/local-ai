---
name: video-prompt
description: Write prompts for text-to-video and image-to-video models: subject, action, camera, lighting, style, aspect and duration, with variants. Use for any request to generate or improve a video prompt.
---
# Video prompt

1. **Ask only what is missing**, in one message: the idea, the target model (its limits differ),
   mood, aspect ratio, duration, and whether a reference image or character must stay consistent.
   Look up the user's own proven prompts first:
   `localcode search "<idea>" --path ~/.local/share/localcode/knowledge/videoprompt` and reuse what
   worked, saying which file you borrowed from.
2. **One shot, one moment.** A clip is a single continuous shot of a few seconds. One subject, one
   main action, one camera move. Split larger ideas with the `shot-list` skill.
3. **Fill every slot** concretely, in this order of importance:
   - Subject: who or what, with 2-3 identifying details (age, clothing, material, colour).
   - Action: one verb phrase that happens in the clip (what changes from start to end).
   - Setting: where and when, with a few specific props.
   - Camera: shot size plus movement ("slow dolly in, low angle").
   - Lighting: source, direction, colour, time of day.
   - Style: a medium or reference look (35 mm film, anime cel, documentary) and colour palette.
4. **Write positively.** Say what you want, not what to avoid ("empty street", not "no people").
   Concrete nouns and verbs over adjectives like "beautiful" or "cinematic".
5. **Give three variants** that differ in one dimension each (camera, lighting, style) and say
   how they differ, so the user can iterate.
6. **Check.** Put the brief in the labelled format below and run
   `localcode promptcheck --text '<brief>'` on it (single quotes, `\n` between lines, no pipes). Fix every ERROR. The default limits are placeholders; tell the user to set the real
   ones for their model in `video-models.json`.

## Output format (one block per variant)
```
Subject: ...
Action: ...
Setting: ...
Camera: ...
Lighting: ...
Style: ...
Aspect: 16:9
Duration: 8s
Final prompt: one paragraph, in plain sentences, ready to paste.
```
After the blocks: `Check:` result, `Differences:` one line per variant, and `Unknowns:` what depends
on the user's model (limits, whether it supports audio or image references).
Do not name real people or copyrighted characters in a prompt, and do not write prompts meant to
deceive people with realistic fake footage of real events or individuals.
