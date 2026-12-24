---
paths:
  - "**/*.html"
  - "**/*.astro"
  - "**/*.jsx"
  - "**/*.tsx"
  - "**/*.css"
  - "**/*.scss"
  - "**/*.htm"
  - "**/*.ejs"
  - "**/*.hbs"
  - "**/*.vue"
  - "**/*.svelte"
---
# Web UI (templates, components, stylesheets)

- UI Consistency: Give screens and similar features the same look and behavior so they can be used without explanatory text. Show order, state and change through position, motion, shape and emphasis before adding text, and write any explanation still needed briefly, in the words the screen's own users use (standard terms without glosses in a tool for developers, no technical terms on a screen for everyone), with hover hints (tooltips) where a control needs one, and keep decoration restrained except on a screen meant to impress (a demo, a landing page).
- Task-Oriented Screens: Group controls and information by the thing the user operates or wants to do, under its name, not by the API's endpoints or fields, and lay out controls that stand for a physical device like that device. Put the main content first, show values as labeled controls rather than raw JSON or internal names, and leave rare operations to an advanced page.
- Screen Widths: Design for a phone's width as well as the desktop's, and when a change affects what the screen shows, check layout, wrapping and ease of operation at both in a real browser. Before handing off a new or rearranged screen, read it as a first-time user who does not know the internals: the current state and the main action should be clear without an explanation.
- Values: A screen that shows changing state refreshes itself while it is open and shows when its values were taken. Offer a copy control for values the user takes elsewhere (a URL, a password). Show a secret only where the user must read or copy it, masked until they reveal it.
- Visual Direction: When the request leaves the look open (「格好良く」「映えるように」), offer two or three working variants, switchable by URL, on real or sample data, and name the constraints you added (colors or motifs you avoided) before building them. When the request names a model to match (another product, screen or design), compare screenshots of both before reporting.
- Dialogs: Use <dialog> or an in-page message component instead of alert()/confirm().
- Screen States: Show the loading, error and empty states a view can actually reach; an empty state says why it is empty and what the user can do next, where known. Prevent a duplicate submission while a request is pending, from every way of submitting (button, Enter key), where sending twice would cause harm; this does not replace making the server side safe to run twice.
- Forms: Show a field's error next to that field with how to fix it, and errors that involve several fields or the whole submission at the form; keep what the user entered when submission fails, except passwords and other secrets. Where an error would reveal something the user may not know (whether an account exists, on a sign-in or reset form), show one message for the whole form and return the same response (status, redirect) either way. Checks in the browser are for the user's convenience and do not replace the server's validation.
- Destructive Actions: Before an action that cannot be undone (a permanent delete, a payment), show what will be lost or changed and ask for confirmation, unless the flow already shows that on the final step and its control names the action (Delete, Pay); where an existing undo reverses all of the action's effects, offer it instead of a confirmation.
- Hand-off: After changing UI, start the project's dev server (or another local server or playground with sample data) and give the user the URL to try the change themselves, after opening that URL and confirming that the changed part shows there (serve mock or sample data when the connected API does not return the new fields yet), in addition to (not instead of) checking it yourself in a real browser. In a non-interactive run (a subagent, `codex exec` and the like), stop any server you started before finishing and report the command that starts it instead of a URL, so no background process is left behind.
