# Official source distillation

## Authority

- Apple documentation: <https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views>
- DocC identifier: `doc://com.apple.SwiftUI/documentation/SwiftUI/Applying-Liquid-Glass-to-custom-views`
- Article title: “Applying Liquid Glass to custom views”
- Article abstract: configure, combine, and morph custom views with Liquid Glass effects.
- Distillation checked: 2026-08-30.

Re-fetch the live page and inspect the active SwiftUI SDK interfaces before relying on exact
availability or signatures. Apple can revise documentation between SDK seeds.

## Apple article model

Apple presents custom Liquid Glass as four connected operations:

1. Apply and configure an effect with `glassEffect(_:in:)`.
2. Combine multiple effects with `GlassEffectContainer`, with spacing controlling how nearby
   shapes blend and participate in transitions.
3. Combine several geometries into one material with `glassEffectUnion(id:namespace:)` when that
   is the intended stationary result.
4. Morph effects during view-hierarchy changes with `glassEffectID(_:in:)`, a shared namespace,
   `GlassEffectTransition`, and an animated state mutation.

The article also makes these implementation points:

- The default effect uses regular glass in a capsule; custom shapes are appropriate when the
  component geometry calls for them.
- Tint communicates prominence rather than serving as arbitrary decoration.
- `interactive()` gives a custom component the responsive touch/pointer behavior associated with
  system glass controls.
- Apply the effect after modifiers that affect the view's appearance, because the modifier
  captures content for the container's rendering.
- Container spacing and child layout spacing jointly determine when effects merge at rest and
  when nearby inserted/removed effects can morph.
- Matched-geometry glass transitions suit related nearby effects; materialization suits simpler
  or more distant insertion/removal. System glass transitions do more than opacity.
- Too many custom effects or containers can degrade rendering performance; limit simultaneous
  use and measure UI performance.

## Boundaries of this distillation

The article is not a complete macOS application design system, accessibility matrix, deployment
fallback specification, API-availability ledger, hit-testing guide, or performance acceptance
plan. Use the companion `liquid-glass`, `liquid-glass-motion`, and `apple-motion-feel` skills for
those concerns, and prefer active SDK interfaces over any local text when they disagree.

