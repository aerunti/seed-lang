# Ir charged to one instruction address in a callgrind --dump-instr profile.
# An instruction that never executed is absent, so a missing line is zero. The
# `seen` guard and the empty address are the shell gate's own: a binary with no
# vector store has no address, and an empty want would match header fields.
{
  if (want == "") { print 0; answered = 1; exit }
  if ($1 ~ /^0x/) { a = strtonum($1); seen = 1 }
  else if ($1 ~ /^\+/ && seen) a += strtonum(substr($1, 2))
  if (seen && a == want + 0) { print $NF; answered = 1 }
}
END { if (!answered) print 0 }
