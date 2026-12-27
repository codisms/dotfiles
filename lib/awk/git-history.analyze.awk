function glob_to_regex(pat,    i, c, next_c, rx) {
  rx = "^"
  for (i = 1; i <= length(pat); i++) {
    c = substr(pat, i, 1)
    if (c == "*") {
      next_c = substr(pat, i + 1, 1)
      if (next_c == "*") {
        if (substr(pat, i + 2, 1) == "/") {
          rx = rx "(.*/)?"
          i += 2
        } else {
          rx = rx ".*"
          i += 1
        }
      } else {
        rx = rx "[^/]*"
      }
    } else if (c == "?") {
      rx = rx "[^/]"
    } else if (c ~ /[.+^${}()|\[\]\\]/) {
      rx = rx "\\" c
    } else {
      rx = rx c
    }
  }
  return rx "$"
}

function path_matches(path,    idx, pat) {
  for (idx = 1; idx <= num_pats; idx++) {
    pat = pats[idx]
    if (pat ~ /[*?\[]/) {
      if (path ~ pat_rx[idx]) return 1
    } else if (substr(pat, length(pat), 1) == "/") {
      if (index(path, pat) == 1) return 1
    } else {
      if (path == pat || index(path, pat "/") == 1) return 1
    }
  }
  return 0
}

ARGIND == 1 {
  if ($0 != "") {
    pats[++num_pats] = $0
    if ($0 ~ /[*?\[]/) pat_rx[num_pats] = glob_to_regex($0)
  }
  next
}

ARGIND == 2 {
  blob_raw[$1] = $2 + 0
  blob_disk[$1] = $3 + 0
  next
}

ARGIND == 3 {
  sha = $1
  path = $2
  path_has_sha[path, sha] = 1
  sha_paths[sha, ++sha_path_cnt[sha]] = path
  all_paths[path] = 1
}

END {
  for (p in all_paths) {
    if (path_matches(p)) {
      targets[p] = 1
      for (k in path_has_sha) {
        split(k, kp, SUBSEP)
        if (kp[1] == p) {
          target_shas[kp[2]] = 1
        }
      }
    }
  }

  for (p in targets) related_targets[p] = 1
  for (s in target_shas) related_shas[s] = 1
  changed = 1
  while (changed) {
    changed = 0
    for (s in related_shas) {
      for (i = 1; i <= sha_path_cnt[s]; i++) {
        p = sha_paths[s, i]
        if (!(p in related_targets)) {
          related_targets[p] = 1
          followed_paths[p] = 1
          changed = 1
          for (k in path_has_sha) {
            split(k, kp, SUBSEP)
            if (kp[1] == p && !(kp[2] in related_shas)) {
              related_shas[kp[2]] = 1
            }
          }
        }
      }
    }
  }

  if (follow == 1) {
    for (p in related_targets) targets[p] = 1
    for (s in related_shas) target_shas[s] = 1
  } else {
    for (p in followed_paths) {
      other_paths[p] = 1
      for (k in path_has_sha) {
        split(k, kp, SUBSEP)
        if (kp[1] == p) other_shas[kp[2]] = 1
      }
    }
  }

  for (p in targets) {
    revs = 0
    p_disk = 0
    for (k in path_has_sha) {
      split(k, kp, SUBSEP)
      if (kp[1] == p) {
        revs++
        p_disk += blob_disk[kp[2]]
      }
    }
    kind = (p in followed_paths) ? "followed" : "target"
    printf "PURGE\t%s\t%d\t%d\t%s\n", kind, revs, p_disk, p
  }

  for (p in other_paths) {
    revs = 0
    p_disk = 0
    for (k in path_has_sha) {
      split(k, kp, SUBSEP)
      if (kp[1] == p) {
        revs++
        p_disk += blob_disk[kp[2]]
      }
    }
    printf "OTHER\trenamed\t%d\t%d\t%s\n", revs, p_disk, p
  }

  for (s in target_shas) {
    if (follow == 0 && (s in other_shas)) {
      shared_disk += blob_disk[s]
      shared_blob_cnt++
    } else {
      reclaim_disk += blob_disk[s]
      reclaim_blob_cnt++
    }
  }
  printf "SUMMARY\t%d\t%d\t%d\t%d\n",
    reclaim_blob_cnt + 0, reclaim_disk + 0, shared_blob_cnt + 0, shared_disk + 0
}
