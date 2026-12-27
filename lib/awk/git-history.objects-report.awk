function color_path(p) {
  if (substr(p, length(p), 1) == "/") return BLU p RST
  return WHT p RST
}

function color_status(s) {
  if (s == "active") return GRN s RST
  if (s == "deleted") return RED s RST
  return DIM s RST
}

NF == 0 { next }

{
  n++
  raw_arr[n] = $1 + 0
  packed_arr[n] = $2 + 0
  revs_arr[n] = $3 + 0
  status_arr[n] = $4
  path_arr[n] = $5

  grand_raw += raw_arr[n]
  grand_packed += packed_arr[n]
  grand_revs += revs_arr[n]
}

END {
  header = (depth > 0) ? "PATH" : "FILE"
  if (tree_mode == 1) {
    printf "%s%s%s\t%sSTATUS%s\t%sREVS%s\t%sSIZE%s\t%sPACKED%s\t%sSHARE%s\n",
      BOLD, header, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST
  } else {
    printf "%s%s%s\t%sSTATUS%s\t%sREVS%s\t%sSIZE%s\t%sPACKED%s\n",
      BOLD, header, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST
  }

  grand_metric = (sort_col == "size") ? grand_raw : grand_packed

  for (i = 1; i <= n; i++) {
    if (limit == 0 || count < limit) {
      c_path = color_path(path_arr[i])
      c_stat = color_status(status_arr[i])
      c_revs = WHT fmt_count(revs_arr[i]) RST
      c_size = CYN fmt_size(raw_arr[i]) RST
      c_pack = BCYN fmt_size(packed_arr[i]) RST

      if (tree_mode == 1) {
        metric = (sort_col == "size") ? raw_arr[i] : packed_arr[i]
        printf "%s\t%s\t%s\t%s\t%s\t%s\n",
          c_path, c_stat, c_revs, c_size, c_pack, make_bar(metric, grand_metric)
      } else {
        printf "%s\t%s\t%s\t%s\t%s\n",
          c_path, c_stat, c_revs, c_size, c_pack
      }
      count++
    } else {
      other_items++
      other_revs += revs_arr[i]
      other_raw += raw_arr[i]
      other_packed += packed_arr[i]
    }
  }

  label = (depth > 0) ? "entries" : "files"

  if (raw_mode == 0 && no_others == 0 && other_items > 0) {
    o_name = sprintf("%sothers (%s %s)%s", DIM, commas(other_items), label, RST)
    o_stat = DIM "-" RST
    o_revs = DIM fmt_count(other_revs) RST
    o_size = CYN fmt_size(other_raw) RST
    o_pack = BCYN fmt_size(other_packed) RST

    if (tree_mode == 1) {
      other_metric = (sort_col == "size") ? other_raw : other_packed
      printf "%s\t%s\t%s\t%s\t%s\t%s\n",
        o_name, o_stat, o_revs, o_size, o_pack, make_bar(other_metric, grand_metric)
    } else {
      printf "%s\t%s\t%s\t%s\t%s\n",
        o_name, o_stat, o_revs, o_size, o_pack
    }
  }

  if (raw_mode == 0 && n > 0) {
    t_name = sprintf("%sTOTAL (%s %s)%s", BOLD, commas(n), label, RST)
    t_stat = DIM "-" RST
    t_revs = BOLD fmt_count(grand_revs) RST
    t_size = BCYN fmt_size(grand_raw) RST
    t_pack = BCYN fmt_size(grand_packed) RST

    if (tree_mode == 1) {
      printf "%s\t%s\t%s\t%s\t%s\t%s\n",
        t_name, t_stat, t_revs, t_size, t_pack, make_bar(grand_metric, grand_metric)
    } else {
      printf "%s\t%s\t%s\t%s\t%s\n",
        t_name, t_stat, t_revs, t_size, t_pack
    }
  }
}
