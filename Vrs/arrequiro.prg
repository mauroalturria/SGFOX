Select arreglo
Set Step On

Scan
	mid = id_a
	minroq = id_b
	Select protquir
	Locate For Id = mid
	If Nvl(quirofano ,0)=0
		Replace quirofano With minroq
	Else
		Set Step On
	Endif
	Select arreglo
Endscan
