---
name: apple-swiftui-custom-liquid-glass
description: >-
  Apple-first workflow for applying Liquid Glass to custom SwiftUI views. Use when designing,
  implementing, reviewing, or testing glassEffect, GlassEffectContainer, glassEffectUnion,
  glassEffectID, GlassEffectTransition, custom glass shapes or tints, interactive custom glass,
  and custom Liquid Glass performance. This skill distills Apple's SwiftUI article "Applying
  Liquid Glass to custom views" and must be used with the installed liquid-glass and
  liquid-glass-motion skills for availability corrections, accessibility, motion, AppKit,
  fallbacks, known defects, and Instruments evidence.
---

# Apple SwiftUI custom Liquid Glass

This is a concise operating skill derived from Apple's official SwiftUI article
"Applying Liquid Glass to custom views". Read `references/official-article.md` completely before
changing source. Treat the live Apple documentation and the active SDK interfaces as authority;
this local distillation is a routing aid, not a frozen replacement for either.

## Required companion skills

For any implementation or review, also read and apply:

1. `liquid-glass`, beginning with its mandatory
   `references/availability-and-sdk27.md` availability firewall.
2. `liquid-glass-motion` whenever the design includes morphing, transitions, animation, Reduce
   Motion behavior, or performance profiling.
3. `apple-motion-feel` whenever selecting springs, durations, gesture handoff, or interruption
   behavior.

If those skills are missing, pause implementation and report the missing dependency. Do not
invent APIs from memory.

## Apple-first workflow

1. **Prefer native components.** Determine whether a standard toolbar, button, search field,
   sidebar, sheet, menu, or other SwiftUI component already supplies the correct system material.
   Use custom glass only for genuinely custom functional chrome.
2. **Establish the content layer first.** A glass surface needs meaningful surrounding content and
   hierarchy. Keep content and functional controls distinct; do not turn every card or data row
   into glass.
3. **Apply and configure deliberately.** Use `glassEffect(_:in:)` after modifiers that determine
   layout and appearance. Choose a shape that matches the component, tint only to communicate
   prominence, and add `interactive()` only when the custom surface actually responds to touch or
   pointer input.
4. **Group related effects.** Put nearby custom glass surfaces in one `GlassEffectContainer`.
   Choose container spacing alongside layout spacing because that relationship controls when
   shapes blend and whether transitions can morph.
5. **Unify only when one material is intended.** Use `glassEffectUnion(id:namespace:)` when several
   view geometries should contribute to one stationary glass surface. IDs, effects, and shapes
   must be intentionally compatible.
6. **Morph hierarchy changes with system transitions.** Give effects unique IDs in a shared
   namespace using `glassEffectID(_:in:)`. Mutate insertion or removal inside an explicit
   animation. Use matched geometry when shapes are close enough for a spatial relationship; use
   materialization for simpler or distant insertion/removal. Never imitate glass morphing with a
   plain opacity fade.
7. **Bound rendering cost.** Limit simultaneously visible custom effects and containers. Prove
   smoothness with an Instruments trace on representative hardware and populated production-like
   data before calling the design complete.
8. **Verify the experience, not screenshots alone.** Exercise pointer and keyboard interaction,
   hit targets, interruption, window resizing, light and dark appearance, Increase Contrast,
   Reduce Transparency, Reduce Motion, and the deployment target's fallback path.

## Review questions

- Is each custom glass surface functional chrome, or is glass being used as decoration?
- Could a standard native control provide the same behavior and material automatically?
- Does every visible control have a real action, truthful enabled/disabled state, keyboard path,
  accessibility label/value, and adequate hit target?
- Is `glassEffect` ordered after appearance/layout modifiers?
- Are neighboring effects in one intentional container with reviewed spacing?
- Are union and transition IDs stable, unique in their namespace, and tied to real hierarchy
  changes?
- Does the non-glass fallback remain usable and visually coherent?
- Are light, dark, contrast, transparency, motion, resize, and large-data states evidenced?
- Has performance been measured rather than inferred?

## Prohibited shortcuts

- Do not blanket every panel, card, list row, metric, or background in glass.
- Do not use glass to hide weak information architecture or unclear action hierarchy.
- Do not add `interactive()` to a noninteractive surface.
- Do not stack independent glass layers or create a container per control.
- Do not claim correctness from one simulator screenshot.
- Do not use a remembered or blog-only symbol without checking the active SDK.
- Do not trade functional state, accessibility, legibility, or performance for visual novelty.

