# Перевіряє, що файли мають чинний цифровий підпис (Authenticode) із міткою
# часу. Без мітки часу підпис «зламається», щойно мине строк сертифіката.
param([Parameter(Mandatory)][string[]]$Paths)
$bad = 0
foreach ($p in $Paths) {
  $s = Get-AuthenticodeSignature -FilePath $p
  $who = if ($s.SignerCertificate) { $s.SignerCertificate.Subject } else { '-' }
  "{0}: {1}; {2}" -f (Split-Path $p -Leaf), $s.Status, $who
  if ($s.Status -ne 'Valid') { $bad++; continue }
  if (-not $s.TimeStamperCertificate) { "  немає мітки часу"; $bad++ }
}
if ($bad) { throw "без чинного підпису: $bad" }
