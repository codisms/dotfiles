function color_op(op, is_del, is_ren) {
  if (is_del == 1) return RED op RST
  if (is_ren == 1) return MAG op RST
  if (op ~ /^A/) return GRN op RST
  return BYEL op RST
}

function dirname_of(p,    i) {
  for (i = length(p); i >= 1; i--) {
    if (substr(p, i, 1) == "/") return substr(p, 1, i - 1)
  }
  return ""
}

function basename_of(p,    i) {
  for (i = length(p); i >= 1; i--) {
    if (substr(p, i, 1) == "/") return substr(p, i + 1)
  }
  return p
}

function format_rename_path(old_p, new_p) {
  if (dirname_of(old_p) == dirname_of(new_p)) {
    return basename_of(old_p) " -> " basename_of(new_p)
  }
  return old_p " -> " new_p
}

NF == 0 { next }

$1 == "M" {
  n++
  sha_arr[n] = $2
  hash_arr[n] = $3
  date_arr[n] = $4
  op_arr[n] = $5
  old_path_arr[n] = $6
  new_path_arr[n] = $7
  subj_arr[n] = $8
  del_arr[n] = $9 + 0
  ren_arr[n] = $10 + 0
  if (ren_arr[n] == 1 || new_path_arr[n] != target) path_col_needed = 1
  next
}

$1 == "S" {
  raw_map[$2] = $3 + 0
  disk_map[$2] = $4 + 0
  next
}

END {
  for (i = 1; i <= n; i++) {
    if (del_arr[i] == 1) {
      r = 0; d = 0
    } else {
      s = sha_arr[i]
      r = raw_map[s]
      d = disk_map[s]
      if (!counted_sha[s]++) {
        blob_revs++
        grand_raw += r
        grand_packed += d
      }
    }
  }

  if (tree_mode == 1) {
    if (path_col_needed) {
      printf "%sCOMMIT%s\t%sDATE%s\t%sCHANGE%s\t%sSIZE%s\t%sPACKED%s\t%sSHARE%s\t%sPATH%s\t%sSUBJECT%s\n",
        BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST
    } else {
      printf "%sCOMMIT%s\t%sDATE%s\t%sCHANGE%s\t%sSIZE%s\t%sPACKED%s\t%sSHARE%s\t%sSUBJECT%s\n",
        BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST
    }
  } else {
    if (path_col_needed) {
      printf "%sCOMMIT%s\t%sDATE%s\t%sCHANGE%s\t%sSIZE%s\t%sPACKED%s\t%sPATH%s\t%sSUBJECT%s\n",
        BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST
    } else {
      printf "%sCOMMIT%s\t%sDATE%s\t%sCHANGE%s\t%sSIZE%s\t%sPACKED%s\t%sSUBJECT%s\n",
        BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST
    }
  }

  grand_metric = (sort_col == "size") ? grand_raw : grand_packed
  shown = 0
  for (i = 1; i <= n; i++) {
    if (limit > 0 && shown >= limit) break
    if (del_arr[i] == 1) {
      r = 0; d = 0
    } else {
      s = sha_arr[i]
      r = raw_map[s]
      d = disk_map[s]
    }
    c_hash = WHT hash_arr[i] RST
    c_date = DIM date_arr[i] RST
    c_op   = color_op(op_arr[i], del_arr[i], ren_arr[i])
    c_size = (del_arr[i] == 1) ? (DIM fmt_size(r) RST) : (CYN fmt_size(r) RST)
    c_pack = (del_arr[i] == 1) ? (DIM fmt_size(d) RST) : (BCYN fmt_size(d) RST)
    c_subj = WHT subj_arr[i] RST
    if (ren_arr[i] == 1) {
      c_path = MAG format_rename_path(old_path_arr[i], new_path_arr[i]) RST
    } else if (new_path_arr[i] != target) {
      c_path = MAG new_path_arr[i] RST
    } else {
      c_path = DIM new_path_arr[i] RST
    }
    if (tree_mode == 1) {
      metric = (sort_col == "size") ? r : d
      if (path_col_needed) {
        printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n",
          c_hash, c_date, c_op, c_size, c_pack, make_bar(metric, grand_metric), c_path, c_subj
      } else {
        printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\n",
          c_hash, c_date, c_op, c_size, c_pack, make_bar(metric, grand_metric), c_subj
      }
    } else {
      if (path_col_needed) {
        printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\n",
          c_hash, c_date, c_op, c_size, c_pack, c_path, c_subj
      } else {
        printf "%s\t%s\t%s\t%s\t%s\t%s\n",
          c_hash, c_date, c_op, c_size, c_pack, c_subj
      }
    }
    shown++
  }

  if (raw_mode == 0) {
    tot_label = sprintf("%sTOTAL (%s revs)%s", BOLD, commas(blob_revs + 0), RST)
    tot_size  = sprintf("%s%s%s", BCYN, fmt_size(grand_raw), RST)
    tot_pack  = sprintf("%s%s%s", BCYN, fmt_size(grand_packed), RST)
    if (tree_mode == 1) {
      if (path_col_needed) {
        printf "%s\t%s-%s\t%s-%s\t%s\t%s\t%s\t%s-%s\t%s-%s\n",
          tot_label, DIM, RST, DIM, RST, tot_size, tot_pack, make_bar(grand_metric, grand_metric), DIM, RST, DIM, RST
      } else {
        printf "%s\t%s-%s\t%s-%s\t%s\t%s\t%s\t%s-%s\n",
          tot_label, DIM, RST, DIM, RST, tot_size, tot_pack, make_bar(grand_metric, grand_metric), DIM, RST
      }
    } else {
      if (path_col_needed) {
        printf "%s\t%s-%s\t%s-%s\t%s\t%s\t%s-%s\t%s-%s\n",
          tot_label, DIM, RST, DIM, RST, tot_size, tot_pack, DIM, RST, DIM, RST
      } else {
        printf "%s\t%s-%s\t%s-%s\t%s\t%s\t%s-%s\n",
          tot_label, DIM, RST, DIM, RST, tot_size, tot_pack, DIM, RST
      }
    }
  }
}
