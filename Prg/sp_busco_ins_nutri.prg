 
mret = sqlexec(mcon1,"SELECT Insumos.INS_codinsumo, Insumos.INS_descriinsumo, Insumos.INS_codpuntero " +;	
	" FROM Insumospermisos INNER JOIN  Insumos on Insumospermisos.INS_codpuntero = Insumos.INS_codpuntero "+;
 	" WHERE   INP_perfil =  16  AND  INP_permitecarga = 1 "+;
 	" ORDER BY Insumos.INS_descriinsumo","mwkinsnutri")
 
If mret <= 0
	Do log_errores With Error(), Message(), Message(1), Program(), Lineno()
	Messagebox("ERROR EN LA GENERACION DEL CURSOR",16, "VALIDACION")
Endif 

