<!-- Answer the questions below. The rules, and the commands for the checks: https://github.com/TuguiDragos/Peel/blob/main/CONTRIBUTING.md -->

### What does this change?

<!-- One change per pull request. -->

### What goes wrong without it?

<!-- The problem, and how to see it. Link the issue or the discussion if there is one. -->

### How did you test it?

<!-- The test that failed before the change and passes after it, and the page or command you checked it on. -->

### What could you not check?

<!-- Anything you could not check on your Mac, and why, so I can check it before merging. If nothing, say so. -->

### Did an assistant help?

<!-- If one did, say exactly how: what it wrote, reviewed, or translated, and what you checked yourself. If none did, delete this section. -->

### Checklist

- [ ] The problem was proved on a Mac before anything changed
- [ ] The code that depends on the change was read and checked too
- [ ] Every removal goes through `TrashService`, so nothing is deleted for good
- [ ] Nothing the change left unused stays behind
- [ ] The documents say what changed
- [ ] The tests and the checks pass locally, with no warnings
- [ ] If it changes how Peel looks, it is a small fix, not a redesign

<!-- New interface text is in English. It makes StringCatalogTests fail until it is translated, which is expected: I add the translations before merging. -->
