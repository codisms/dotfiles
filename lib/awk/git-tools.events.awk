# Expects either:
#   -v target="<single_path>"  (BFS rename-following mode for git-analyze)
#   -v wanted_file="<path>"    (explicit target-list mode for git-obliterate)

BEGIN {
  if (wanted_file != "") {
    while ((getline line < wanted_file) > 0) {
      if (line != "") wanted[line] = 1
    }
    close(wanted_file)
  }
}

NF == 0 { next }

$1 == "COMMIT" {
  cur_hash = substr($2, 1, 7)
  cur_date = $3
  cur_subj = $4
  next
}

/^:/ {
  split($1, meta, " ")
  new_sha = meta[4]
  status = meta[5]
  old_path = $2
  new_path = (NF >= 3 && $3 != "") ? $3 : $2

  ev_idx++
  ev_hash[ev_idx] = cur_hash
  ev_date[ev_idx] = cur_date
  ev_subj[ev_idx] = cur_subj
  ev_sha[ev_idx] = new_sha
  ev_status[ev_idx] = status
  ev_old[ev_idx] = old_path
  ev_new[ev_idx] = new_path

  if (wanted_file == "" && status ~ /^[RC]/ && NF >= 3 && $3 != "" && $2 != $3) {
    adj_cnt[old_path]++
    adj[old_path, adj_cnt[old_path]] = new_path
    adj_cnt[new_path]++
    adj[new_path, adj_cnt[new_path]] = old_path
  }
}

END {
  if (wanted_file == "") {
    wanted[target] = 1
    q[1] = target
    head = 1
    tail = 1
    while (head <= tail) {
      cur = q[head++]
      for (i = 1; i <= adj_cnt[cur]; i++) {
        nxt = adj[cur, i]
        if (!(nxt in wanted)) {
          wanted[nxt] = 1
          q[++tail] = nxt
        }
      }
    }
  }

  for (e = 1; e <= ev_idx; e++) {
    old_p = ev_old[e]
    new_p = ev_new[e]
    status = ev_status[e]
    new_sha = ev_sha[e]
    is_ren = (status ~ /^[RC]/ && old_p != new_p)

    if (!(old_p in wanted) && !(new_p in wanted)) continue

    is_deleted = (status ~ /^D/ || new_sha ~ /^0+$/)
    if (is_deleted) {
      key = "DEL:" ev_hash[e] ":" new_p
    } else if (is_ren) {
      key = "REN:" ev_hash[e] ":" old_p "->" new_p
    } else {
      key = "BLOB:" new_sha ":" new_p
    }

    if (!seen[key]++) {
      order[++n] = key
      c_sha[key] = is_deleted ? "0000000000000000000000000000000000000000" : new_sha
      c_hash[key] = ev_hash[e]
      c_date[key] = ev_date[e]
      c_status[key] = status
      c_old_path[key] = old_p
      c_new_path[key] = new_p
      c_subj[key] = ev_subj[e]
      c_del[key] = is_deleted ? 1 : 0
      c_ren[key] = is_ren ? 1 : 0
    }
  }

  for (i = 1; i <= n; i++) {
    k = order[i]
    printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%d\t%d\n",
      c_sha[k], c_hash[k], c_date[k], c_status[k], c_old_path[k], c_new_path[k], c_subj[k], c_del[k], c_ren[k]
  }
}
