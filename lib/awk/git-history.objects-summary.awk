function matches_prefix(p) {
  if (prefix == "") return 1
  return (p == prefix || index(p, prefix "/") == 1)
}

function display_rel_path(p) {
  if (prefix != "" && index(p, prefix "/") == 1) {
    return substr(p, length(prefix) + 2)
  }
  return p
}

function bucket_path(p,    rel, parts, n, out, i) {
  rel = display_rel_path(p)
  if (depth <= 0) return rel

  n = split(rel, parts, "/")
  if (n <= depth) return rel
  out = parts[1]
  for (i = 2; i <= depth; i++) out = out "/" parts[i]
  return out "/"
}

$1 == "H" {
  if (matches_prefix($2)) {
    head_file[$2] = 1
  }
  next
}

$1 == "O" {
  line = $2
  split(line, meta, " ")
  sha = meta[2]
  raw_size = meta[3] + 0
  disk_size = meta[4] + 0

  path = line
  sub(/^[^ ]+ [^ ]+ [^ ]+ [^ ]+ /, "", path)
  if (path == "") path = "(unnamed blob)"

  if (!matches_prefix(path)) next

  if (raw_size > file_max_raw[path]) file_max_raw[path] = raw_size
  if (!seen_rev[path, sha]++) {
    file_disk[path] += disk_size
    file_revs[path]++
  }
}

END {
  for (p in file_max_raw) {
    if (deleted_only == 1 && (p in head_file)) continue
    b = bucket_path(p)
    bucket_raw[b] += file_max_raw[p]
    bucket_disk[b] += file_disk[p]
    bucket_revs[b] += file_revs[p]
    if (p in head_file) {
      bucket_active[b] = 1
    }
  }

  for (b in bucket_raw) {
    status = (b in bucket_active) ? "active" : "deleted"
    if (deleted_only == 1 && status != "deleted") continue
    printf "%d\t%d\t%d\t%s\t%s\n", bucket_raw[b], bucket_disk[b], bucket_revs[b], status, b
  }
}
