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

NR == FNR {
  raw_map[$1] = $2 + 0
  disk_map[$1] = $3 + 0
  next
}

{
  n++
  sha_arr[n] = $1
  hash_arr[n] = $2
  date_arr[n] = $3
  op_arr[n] = $4
  old_path_arr[n] = $5
  new_path_arr[n] = $6
  subj_arr[n] = $7
  del_arr[n] = $8 + 0
  ren_arr[n] = $9 + 0
}

END {
  if (n == 0) exit
  show_n = (max_rows > 0 && n > max_rows) ? max_rows : n

  printf "%sCOMMIT%s\t%sDATE%s\t%sCHANGE%s\t%sSIZE%s\t%sPACKED%s\t%sPATH%s\t%sSUBJECT%s\n",
    BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST, BOLD, RST

  for (i = 1; i <= show_n; i++) {
    if (del_arr[i] == 1) {
      r_val = 0; d_val = 0
    } else {
      r_val = raw_map[sha_arr[i]]
      d_val = disk_map[sha_arr[i]]
    }
    c_hash = WHT hash_arr[i] RST
    c_date = DIM date_arr[i] RST
    c_op   = color_op(op_arr[i], del_arr[i], ren_arr[i])
    c_size = (del_arr[i] == 1) ? (DIM fmt_size(r_val) RST) : (CYN fmt_size(r_val) RST)
    c_pack = (del_arr[i] == 1) ? (DIM fmt_size(d_val) RST) : (BCYN fmt_size(d_val) RST)
    if (ren_arr[i] == 1) {
      c_path = MAG format_rename_path(old_path_arr[i], new_path_arr[i]) RST
    } else {
      c_path = WHT new_path_arr[i] RST
    }
    c_subj = WHT subj_arr[i] RST

    printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\n",
      c_hash, c_date, c_op, c_size, c_pack, c_path, c_subj
  }
}
