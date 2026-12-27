BEGIN {
  if (mode == "table") {
    n_ra = split(ralign, ra_list, ",")
    for (i = 1; i <= n_ra; i++) {
      if (ra_list[i] != "") is_right[ra_list[i] + 0] = 1
    }
  }
}

function csv_escape(s,    t) {
  t = s
  if (t ~ /[,"\r\n]/) {
    gsub(/"/, "\"\"", t)
    return "\"" t "\""
  }
  return t
}

function vis_len(s,    t) {
  t = s
  gsub(/\033\[[0-9;]*m/, "", t)
  return length(t)
}

function split_ansi(s, out,    plain) {
  plain = s
  out[1] = ""
  out[3] = ""
  if (match(plain, /^(\033\[[0-9;]*m)+/)) {
    out[1] = substr(plain, RSTART, RLENGTH)
  }
  if (match(plain, /(\033\[[0-9;]*m)+$/)) {
    out[3] = substr(plain, RSTART, RLENGTH)
  }
  gsub(/\033\[[0-9;]*m/, "", plain)
  out[2] = plain
}

function trunc_end_ansi(s, max_w,    parts) {
  if (max_w <= 0 || vis_len(s) <= max_w) return s
  split_ansi(s, parts)
  if (max_w <= 3) return parts[1] substr("...", 1, max_w) parts[3]
  return parts[1] substr(parts[2], 1, max_w - 3) "..." parts[3]
}

function trunc_mid_ansi(s, max_w,    parts, p, plen, keep, left_w, right_w, slash_pos, prefix, i) {
  if (max_w <= 0 || vis_len(s) <= max_w) return s
  split_ansi(s, parts)
  p = parts[2]
  plen = length(p)
  if (max_w <= 5) return parts[1] substr("...", 1, max_w) parts[3]

  keep = max_w - 3
  left_w = int(keep * 0.4)
  right_w = keep - left_w

  prefix = substr(p, 1, left_w)
  slash_pos = 0
  for (i = length(prefix); i >= 1; i--) {
    if (substr(prefix, i, 1) == "/") {
      slash_pos = i
      break
    }
  }
  if (slash_pos >= 4) {
    left_w = slash_pos
    right_w = keep - left_w
  }

  return parts[1] substr(p, 1, left_w) "..." substr(p, plen - right_w + 1) parts[3]
}

function make_rule(w,    s, i) {
  s = ""
  for (i = 1; i <= w; i++) s = s "─"
  return DIM s RST
}

NF == 0 { next }

mode == "csv" {
  line = ""
  for (c = 1; c <= NF; c++) {
    line = line (c == 1 ? "" : ",") csv_escape($c)
  }
  print line
  next
}

{
  rows[++nr] = $0
  for (c = 1; c <= NF; c++) {
    w = vis_len($c)
    if (w > col_w[c]) col_w[c] = w
    if (c > max_c) max_c = c
  }
}

END {
  if (mode != "table" || nr == 0) exit

  target_col = (trunc_col == -1) ? max_c : (trunc_col + 0)

  other_w = 0
  for (c = 1; c <= max_c; c++) {
    if (c != target_col) other_w += col_w[c]
    if (c < max_c) other_w += 2
  }

  avail_col = 0
  if (target_col > 0 && term_cols > 0) {
    avail_col = term_cols - other_w
    if (avail_col < 12) avail_col = 12
    if (col_w[target_col] > avail_col) col_w[target_col] = avail_col
  }

  total_w = other_w + (target_col > 0 ? col_w[target_col] : 0)
  if (term_cols > 0 && total_w > term_cols) total_w = term_cols
  rule_line = make_rule(total_w)

  for (r = 1; r <= nr; r++) {
    if (has_footer == 1 && r == nr && nr > 1) {
      print rule_line
    }
    nf = split(rows[r], fields, "\t")
    line = ""
    for (c = 1; c <= nf; c++) {
      val = fields[c]
      if (c == target_col && avail_col > 0) {
        if (trunc_col == -1) val = trunc_end_ansi(val, avail_col)
        else val = trunc_mid_ansi(val, avail_col)
      }
      if (c == nf) {
        if (is_right[c]) {
          pad = col_w[c] - vis_len(val)
          if (pad < 0) pad = 0
          cell = sprintf("%" pad "s", "") val
        } else {
          cell = val
        }
        line = line cell
      } else {
        pad = col_w[c] - vis_len(val)
        if (pad < 0) pad = 0
        if (is_right[c]) {
          cell = sprintf("%" pad "s", "") val
        } else {
          cell = val sprintf("%" pad "s", "")
        }
        line = line cell "  "
      }
    }
    print line
    if (r == 1) {
      print rule_line
    }
  }
}
