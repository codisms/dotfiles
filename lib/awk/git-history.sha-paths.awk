/^:/ {
  split($1, meta, " ")
  old_sha = meta[3]
  new_sha = meta[4]
  if (old_sha !~ /^0+$/ && $2 != "") print old_sha "\t" $2
  if (new_sha !~ /^0+$/) {
    p = (NF >= 3 && $3 != "") ? $3 : $2
    if (p != "") print new_sha "\t" p
  }
}
