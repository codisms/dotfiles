BEGIN {
  if (use_color == 1) {
    RST  = "\033[0m"     # Reset all attributes
    BOLD = "\033[1;97m"  # Bright white (bold)
    DIM  = "\033[0;90m"  # Dark gray (table rules, muted metadata)
    GRN  = "\033[1;92m"  # Bright green
    RED  = "\033[1;91m"  # Bright red
    BYEL = "\033[1;93m"  # Bright yellow
    CYN  = "\033[0;96m"  # Light cyan
    BCYN = "\033[1;96m"  # Light cyan (bold)
    BLU  = "\033[1;94m"  # Bright blue
    MAG  = "\033[1;95m"  # Bright magenta
    WHT  = "\033[0;97m"  # Bright white
  }
}

function commas(num_str,    s, out, len, i, cnt) {
  s = sprintf("%s", num_str)
  len = length(s)
  out = ""
  cnt = 0
  for (i = len; i >= 1; i--) {
    if (cnt > 0 && cnt % 3 == 0) out = "," out
    out = substr(s, i, 1) out
    cnt++
  }
  return out
}

function fmt_count(num_val) {
  if (raw_mode == 1) return sprintf("%.0f", num_val)
  return commas(num_val)
}

function fmt_size(bytes,    kib, s, parts) {
  if (raw_mode == 1) return sprintf("%.0f", bytes)
  kib = bytes / 1024.0
  s = sprintf("%.1f", kib)
  split(s, parts, ".")
  return commas(parts[1]) "." parts[2] " K"
}

function make_bar(val, total,    width, filled, pct, bar, i) {
  width = 20
  pct = (total > 0) ? (val / total) * 100 : 0
  filled = int((pct / 100) * width + 0.5)
  if (filled > width) filled = width
  if (filled < 0) filled = 0
  bar = ""
  for (i = 1; i <= width; i++) {
    if (i <= filled) bar = bar BCYN "█" RST
    else bar = bar DIM "░" RST
  }
  return sprintf("%s %s%5.1f%%%s", bar, WHT, pct, RST)
}
