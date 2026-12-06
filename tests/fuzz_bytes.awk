BEGIN {
  srand(seed)
  for (c = 0; c < n; c++) {
    out = ""
    k = int(rand() * 120) + 1
    for (i = 0; i < k; i++) {
      out = out sprintf("%c", 32 + int(rand() * 95))
    }
    print out
  }
}
