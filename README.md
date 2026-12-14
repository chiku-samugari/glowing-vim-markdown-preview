# 🌟 Glowing Vim Markdown Preview

A lightweight Vim plugin that provides markdown preview using [glow](https://github.com/charmbracelet/glow) - the glamorous command-line markdown renderer.

![Glowing Vim Markdown Preview demo showing markdown rendering with syntax highlighting](./glowing-markdown-preview.gif)

## Why I Built This

I enjoy spending my time writing and working in Vim. Every time I wanted to see how my markdown files looked rendered, I had to break my workflow to redner them. Other plugins require spinning up Node servers and switching to a browser - which completely kills my focus when I'm writing documentation.

I wanted to see my markdown rendered without leaving my terminal. So I built this using glow, which renders beautiful markdown right in the terminal in a split view. You can toggle a preview, see exactly how your writing looks, and get back to work without losing any train of thought or changing windows.

## Features

- **Toggle markdown preview** with a simple key mapping
- **Beautiful rendering** powered by glow's terminal-based styling
- **Split window layout** - preview opens in a vertical split
- **Terminal-based** - works entirely within your terminal environment

## Requirements

- Vim with terminal support (Vim 8.0+ or Neovim)
- [glow](https://github.com/charmbracelet/glow) command-line tool

## Installation

### 1. Install glow

#### macOS
```bash
brew install glow
```

#### Linux
```bash
# Ubuntu/Debian
sudo mkdir -p /etc/apt/keyrings
curl -fsSL https://repo.charm.sh/apt/gpg.key | sudo gpg --dearmor -o /etc/apt/keyrings/charm.gpg
echo "deb [signed-by=/etc/apt/keyrings/charm.gpg] https://repo.charm.sh/apt/ * *" | sudo tee /etc/apt/sources.list.d/charm.list
sudo apt update && sudo apt install glow

# Arch Linux
pacman -S glow

# Or use go
go install github.com/charmbracelet/glow@latest
```

### 2. Install the plugin

#### Manual installation
Copy `markdown-preview.vim` to your Vim plugin directory:
```bash
# For Vim
cp markdown-preview.vim ~/.vim/plugin/

# For Neovim
cp markdown-preview.vim ~/.config/nvim/plugin/
```

## Usage

### Default Key Mapping
- `\mp` - Toggle markdown preview on/off

### Commands
- `:MarkdownPreviewToggle` - Toggle the markdown preview
- `:InPlaceMarkdownPreviewToggle` - Toggle the preview in the current window (no split); the preview replaces the markdown buffer, and toggling again brings it back
- `:MarkdownPreviewReload` - Re-render the split preview at the markdown cursor position (see [Position sync](#position-sync))
- `:MarkdownPreviewSyncSource` - Move the markdown buffer to the split preview's cursor position

### In Preview Window
- `q` - Close the preview and return to your markdown file
- `za`, `zc`, `zo`, `zM`, `zR`, ... - Fold and unfold the sections (see [Folding](#folding))

## How It Works

1. **Open a markdown file** in Vim
2. **Press `\mp`** to open the preview in a vertical split
3. **The preview renders** your current buffer content using glow
4. **Press `q`** in the preview window to close it
5. **Toggle again** with `\mp` to reopen with updated content

## Configuration

The plugin works out of the box, but you can customize the key mapping if desired:

```vim
" Use a different key mapping (example: <Leader>p)
nnoremap <Leader>mp :MarkdownPreviewToggle<CR>
```

### Position sync

The preview opens at the place that corresponds to the cursor position in the markdown buffer. Leaving the in-place preview after moving around in it puts the cursor on the markdown line that corresponds to where you were in the preview; if you did not move, the original position is restored as it was. Closing the split preview never moves the markdown buffer.

The return position is first estimated by interpolation and then corrected by rendering parts of the buffer again (up to 3 times), which is usually exact but takes a moment. To skip the correction and accept a rougher position:

```vim
let g:markdown_preview_refine_position = 0
```

While a split preview is open, two more operations are available from either window. Both leave the cursor in the window it was in:

- `` `m `` (`:MarkdownPreviewReload`) - Render the preview again from the current content of the markdown buffer, and move it to the markdown cursor position
- `` `u `` (`:MarkdownPreviewSyncSource`) - Move the markdown buffer to the line the preview cursor is on. The previous position is kept in the jumplist, so ` `` ` goes back to it. If the markdown buffer was edited after the preview was rendered, reload the preview first to get an accurate position

These keys are taken over only while a split preview is open; otherwise they jump to the marks `m` and `u` as usual.

### Folding

Each heading of the preview starts a fold that lasts until the next heading of the same or a higher level, so the sections can be folded with Vim's usual fold commands in the preview window: `za` toggles the section under the cursor, `zc` / `zo` close and open it, `zM` / `zR` close and open all of them, and `zj` / `zk` move between sections. All sections start open. Reloading the split preview keeps the closed sections closed, except the one the markdown cursor is in.

To turn the folding off:

```vim
let g:markdown_preview_fold = 0
```

## Examples

The plugin beautifully renders various complex markdown elements through glow:

### Code Blocks with Syntax Highlighting
```python
def fibonacci(n):
    """Generate Fibonacci sequence up to n."""
    a, b = 0, 1
    while a < n:
        print(a, end=' ')
        a, b = b, a + b
    print()

fibonacci(100)
```

### Tables
| Feature | Status | Notes |
|---------|--------|-------|
| Syntax Highlighting | ✅ | Supports 200+ languages |
| Tables | ✅ | Auto-formatted |
| Math | ✅ | LaTeX-style rendering |
| Mermaid Diagrams | ✅ | Flowcharts, sequences, etc. |

### Math Equations
```latex
$$
E = mc^2
$$

Inline math: $\sum_{i=1}^{n} x_i = x_1 + x_2 + \cdots + x_n$
```

### Mermaid Diagrams
Mermaid diagrams are not supported *yet* by glow as they do not yet support rendering mermaid diagrams in ASCII. 
You can ask glow to support this feature by upvoting this [issue](https://github.com/charmbracelet/glow/issues/342).

### Task Lists and Complex Lists
- [x] Basic markdown rendering
- [x] Syntax highlighting
- [x] Table support
- [ ] Plugin customization options
  - [x] Key mapping configuration
  - [ ] Theme selection
  - [ ] Window size options

### Blockquotes and Callouts
> **Note**: This plugin leverages glow's powerful rendering engine to display all these elements beautifully in your terminal.

> **Warning**: Make sure glow is installed for the best experience.

### Links and Images
- [Glow Repository](https://github.com/charmbracelet/glow)
- [Vim Documentation](https://vimdoc.sourceforge.net/)

All of these elements render with proper styling, colors, and formatting thanks to glow's terminal-based rendering engine.

## Fallback Behavior

If glow is not installed or terminal support is unavailable, the plugin falls back to displaying the raw markdown content in a split window.

## Acknowledgments

- **[glow](https://github.com/charmbracelet/glow)** by Charm - The beautiful terminal markdown renderer that powers this plugin
- **[Charm](https://charm.sh/)** - For creating amazing terminal-based tools

## License

MIT License - feel free to use, modify, and distribute as you see fit.

## Contributing

Contributions are welcome! Please feel free to submit issues, feature requests, or pull requests.
