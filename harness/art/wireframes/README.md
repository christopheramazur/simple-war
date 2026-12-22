# Wireframes for `hx art concept`

One folder per body: `<body>/<anim>/<frame>_<facing>.png`. Every picture in the chosen animation folders becomes one row of images.

- **Facing** is the last word of the file name: `south` (toward the viewer), `southeast`, `east` (facing right), `northeast`, `north` (away), `northwest`, `west` (facing left), `southwest`. Leave it out for a single view.
- **Frame** is everything before it, with underscores for spaces: `hover_takeoff_east.png`. The words go into the prompt.
- Frames play in name order, so start names with numbers (`1_contact_east.png`), or list them under `order` in `wireframe.toml`.
- **Pictures:** square works best (others are padded). Grey figure, dark outline, flat green background `#34DE40`, the same scale and ground line in every picture, some empty border.
- `wireframe.toml` (optional):

```toml
subject = "a low hover tank with two engine pods"   # the default prompt
key_facing = "southeast"                             # drawn first; sets the design

[anim.move]
order = ["ground", "hover_takeoff", "hover"]
fps = 6

[notes.move]                                         # what to tell the image model for a frame
hover = "Floating half a metre up, engines lit"
```

Add a body: `hx art wireframe new hovertank` (empty) or `--like tank` (a copy to edit), then `hx art wireframe check hovertank`.
`hx art wireframe draw` redraws only the six built-in bodies.
