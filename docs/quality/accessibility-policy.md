# Accessibility Policy (`logixa_design_system`)

Every interactive or data-display widget in `logixa_design_system` must satisfy baseline cross-platform accessibility checks:

1. **Screen Reader Semantics:** Meaningful labels, header flags, selected/checked states, and live announcements for async/loading tables (`tester.ensureSemantics()`).
2. **Keyboard Operability:** Tab traversal, arrow-key navigation with RTL mirroring where horizontal (`LxTabs`), `Home`/`End`, `Enter`/`Space` activation, and `Escape` dismissal.
3. **Focus Restoration:** Overlays, menus, dialogs, and popovers restore focus to the invoking trigger only when focus remains within the overlay or unclaimed.
4. **Motion & Scaling Tolerance:** Respect `MediaQuery.disableAnimations` dynamically mid-flight (`LxEntrance`), maintain readable contrast in Light/Dark/High-Contrast themes, and avoid overflow under large text scale factors.
