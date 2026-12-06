BEGIN {
  srand(seed)
  ntok = split("fn main ( ) { } let x = 1 ; if else while for in 0 .. 3 return struct P : int pub import \"a.sd\" unsafe ref + * [ ] , . true false && || == spawn parallel join rune", TOK, " ")
  for (c = 0; c < n; c++) {
    out = ""
    k = int(rand() * 25) + 1
    for (i = 0; i < k; i++) {
      if (i > 0) out = out " "
      out = out TOK[int(rand() * ntok) + 1]
    }
    print out
  }
}
