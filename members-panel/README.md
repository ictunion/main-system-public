# Members Panel

**Work In Progress!**

Access entry dashboard for organization members.

## Setup

First define configuration starting from example file:

```
cp config.example.json config.json
npm install
```

Configuration happens in compile-time. All compilation options are inlined into artifacts during compilation.

Start development server:

```
npm start
```

Compile production assets:

```
npm run build
```

## Nix

Dev shell (`.envrc`: `use flake "..#members-panel"`):

```
nix develop ..#members-panel
```

Build the package (from the repo root):

```
nix build .#members-panel
```
