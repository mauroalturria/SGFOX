**********************************************************************
** sp_consulta_elegibilidad.prg
**
** PRUEBA. Consulta al servicio de elegibilidad (POST JSON).
**   URL  : https://serviciosdev.sg.com.ar/api/elegibilidad/
**   Body : {"tarea":"<tarea>"}
**
** Tareas soportadas:
**   elegibilidad_aud : auditoria de cambios.
**       data[]: id, fecha ("dd-mm-aaaa hh:mm:ss"), usuario, campo,
**               antes, despues
**   elegibilidad     : sectores y rango de dias.
**       data[]: id, cod_sector, descripcion, dias_desde, dias_hasta,
**               aplica, usuario, fecha_modificacion ("dd-mm-aaaa hh:mm:ss")
**
** Respuesta del servicio (comun a todas las tareas):
**   {"estado": "OK" | "ERROR", "mensaje": "...", "data": [ {...}, ... ]}
**
** Clases:
**   sp_consulta_elegibilidad : hace el POST, parsea con json.prg y deriva
**                              a un metodo por tarea (Procesar_*).
**   elegibilidad_resultado   : resultado devuelto por Consultar().
**
** Uso:
**   loEleg = Newobject("sp_consulta_elegibilidad", "sp_consulta_elegibilidad.prg")
**   loRes  = loEleg.Consultar("elegibilidad")
**   If loRes.lOk
**       loItem = loRes.oData.get(1)        && objeto myObj de json.prg
**       ? loItem.get("cod_sector")         && o loItem._cod_sector
**   Endif
**
** Prueba desde el IDE:
**   Do sp_consulta_elegibilidad                       && elegibilidad_aud
**   Do sp_consulta_elegibilidad With "elegibilidad"
**
** Resultado (elegibilidad_resultado):
**   lOk       : .T. si hubo HTTP 200, el JSON se pudo parsear y estado = "OK".
**   nStatus   : status HTTP devuelto (0 si no hubo respuesta).
**   cTarea    : tarea consultada.
**   cEstado   : valor de "estado" de la respuesta ("OK" / "ERROR").
**   cMensaje  : valor de "mensaje" de la respuesta (o el error local).
**   nCantidad : cantidad de elementos de "data".
**   oData     : "data" tal como lo devuelve json.prg (objeto myArray:
**               .nSize, .get(n)). .Null. si no vino.
**   cRespuesta: responseText crudo, para depurar.
**
** Para agregar una tarea: un #Define, sumarla en TareaValida(), un Case
** en Parsear() y su metodo Procesar_*.
**
** Requiere en el proyecto: prg_crea_xmlhttp.prg, json.prg, log_errores.prg
**********************************************************************

#Define ELEG_URL         "https://serviciosdev.sg.com.ar/api/elegibilidad/"
#Define ELEG_TAREA_AUD   "elegibilidad_aud"
#Define ELEG_TAREA_ELEG  "elegibilidad"
#Define ELEG_TITULO      "Consulta de elegibilidad"


**********************************************************************
** Punto de entrada para pruebas en el IDE.
** Con Newobject() este bloque no se ejecuta; solo corre con DO.
**********************************************************************
Lparameters tcTarea

Local loEleg, loRes, lcTarea

lcTarea = Iif(Vartype(tcTarea) = "C" And !Empty(tcTarea), tcTarea, "ELEG_TAREA_AUD")

 

loEleg = Newobject("sp_consulta_elegibilidad", "sp_consulta_elegibilidad.prg")

* lcTarea: elegibilidad_aud o elegibilidad
lcTarea = ELEG_TAREA_ELEG

loRes  = loEleg.Consultar(lcTarea)

? "cTarea    :", loRes.cTarea
? "lOk       :", loRes.lOk
? "nStatus   :", loRes.nStatus
? "cEstado   :", loRes.cEstado
? "cMensaje  :", loRes.cMensaje
? "nCantidad :", loRes.nCantidad

If !loRes.lOk
	? "cRespuesta:", loRes.cRespuesta
Endif

Return


Define Class sp_consulta_elegibilidad As Custom

	cUrl = ELEG_URL

*--------------------
	Procedure Consultar
	Lparameters tcTarea

	Local loRes, xmlHTTP, lOk, lcJson, lcResp, loErr

	loRes   = Newobject("elegibilidad_resultado", This.ClassLibrary)
	xmlHTTP = ""
	lcResp  = ""
	lcJson  = ""
	loErr   = .Null.

	loRes.cTarea = Iif(Vartype(tcTarea) = "C", Lower(Alltrim(tcTarea)), "")

	If !This.TareaValida(loRes.cTarea)
		loRes.cMensaje = "Tarea no soportada: '" + loRes.cTarea + "'." + Chr(13) + ;
			"Valores posibles: " + ELEG_TAREA_AUD + ", " + ELEG_TAREA_ELEG
		Messagebox(loRes.cMensaje, 48, ELEG_TITULO)
		Return loRes
	Endif

	lcJson = '{"tarea":"' + loRes.cTarea + '"}'

	lOk = prg_crea_xmlhttp(@xmlHTTP)

	If !lOk
		loRes.cMensaje = "No se pudo crear el objeto HTTP."
		Do Log_errores With Error(), loRes.cMensaje, "Error HTTP. " + ELEG_TITULO, Program(), Lineno()
		Return loRes
	Endif

	Wait "Consultando " + loRes.cTarea + ", aguarde ... " Window Nowait

	Try
		xmlHTTP.Open("POST", This.cUrl, .F.)
		xmlHTTP.setRequestHeader("Content-Type", "application/json;charset=utf-8")
		xmlHTTP.setRequestHeader("Cache-Control", "no-cache")
		xmlHTTP.setRequestHeader("Pragma", "no-cache")

		xmlHTTP.Send(lcJson)

		Do While xmlHTTP.readyState <> 4
			DoEvents
		Enddo

		loRes.nStatus = xmlHTTP.Status
		lcResp = xmlHTTP.responseText
	Catch To loErr
		lOk = .F.
	Endtry

	Wait Clear

	If !lOk
		loRes.cMensaje = "No se pudo conectar con el servicio de elegibilidad." + Chr(13) + loErr.Message
		Messagebox(loRes.cMensaje, 16, ELEG_TITULO)
		Do Log_errores With loErr.ErrorNo, loErr.Message, "Error de conexion. " + ELEG_TITULO, Program(), loErr.Lineno
		xmlHTTP = .Null.
	
	Endif

	xmlHTTP = .Null.
	loRes.cRespuesta = Iif(Vartype(lcResp) = "C", lcResp, "")

	If loRes.nStatus <> 200
		loRes.cMensaje = "Problemas con el servicio de elegibilidad." + Chr(13) + "Status : " + Transform(loRes.nStatus)
		Messagebox(loRes.cMensaje, 48, ELEG_TITULO)
		Do Log_errores With Error(), "Error respuesta del servicio. " + ELEG_TITULO, "Status " + Transform(loRes.nStatus), Program(), Lineno()
		Return loRes
	Endif

	If Empty(loRes.cRespuesta)
		loRes.cMensaje = "El servicio de elegibilidad devolvio una respuesta en blanco."
		Messagebox(loRes.cMensaje, 48, ELEG_TITULO)
		Do Log_errores With Error(), loRes.cMensaje, ELEG_TITULO, Program(), Lineno()
		Return loRes
	Endif

	This.Parsear(loRes)

	Return loRes
	Endproc

*--------------------
	Procedure TareaValida
	Lparameters tcTarea

	Return Inlist(tcTarea, ELEG_TAREA_AUD, ELEG_TAREA_ELEG)
	Endproc

*--------------------
** Parte comun: estado / mensaje / data. Lo propio de cada tarea va en Procesar_*.
	Procedure Parsear
	Lparameters toRes

	Local oJson, oDatos, loData, lcDatos, llOk

	lcDatos = toRes.cRespuesta
	oJson   = Newobject('json', 'json.prg')
	oDatos  = oJson.decode(lcDatos)

	If !Empty(oJson.cError) Or Vartype(oDatos) <> "O"
		toRes.cMensaje = "No se pudo interpretar la respuesta del servicio." + Chr(13) + oJson.cError
		Messagebox(toRes.cMensaje, 16, ELEG_TITULO)
		Do Log_errores With Error(), oJson.cError, "Error Parser. " + ELEG_TITULO, Program(), Lineno()
		oJson = .Null.
		Return .F.
	Endif

	toRes.cEstado  = Upper(Alltrim(Transform(oDatos.Get("estado"))))
	toRes.cMensaje = Alltrim(Transform(oDatos.Get("mensaje")))

	If toRes.cEstado <> "OK"
		Messagebox(Iif(Empty(toRes.cMensaje), "El servicio devolvio estado " + toRes.cEstado + ".", toRes.cMensaje), 48, ELEG_TITULO)
		Do Log_errores With Error(), toRes.cMensaje, "Estado " + toRes.cEstado + ". " + ELEG_TITULO, Program(), Lineno()
		oJson  = .Null.
		oDatos = .Null.
		Return .F.
	Endif

	loData = oDatos.Get("data")

	If Vartype(loData) = "O" And Pemstatus(loData, "nSize", 5)
		toRes.oData     = loData
		toRes.nCantidad = loData.nSize
	Endif

	Do Case
	Case toRes.cTarea == ELEG_TAREA_AUD
		llOk = This.Procesar_Aud(toRes)
	Case toRes.cTarea == ELEG_TAREA_ELEG
		llOk = This.Procesar_Elegibilidad(toRes)
	Otherwise
		llOk = .F.
	Endcase

	toRes.lOk = llOk

	oJson  = .Null.
	oDatos = .Null.
	loData = .Null.

	Return llOk
	Endproc

*--------------------
** Tarea elegibilidad_aud.
** Campos de cada elemento de toRes.oData:
**   id N, fecha C ("dd-mm-aaaa hh:mm:ss"), usuario C, campo C, antes C, despues C
	Procedure Procesar_Aud
	Lparameters toRes

	Return .T.
	Endproc

*--------------------
** Tarea elegibilidad.
** Campos de cada elemento de toRes.oData:
**   id N, cod_sector C, descripcion C, dias_desde N, dias_hasta N, aplica N,
**   usuario C, fecha_modificacion C ("dd-mm-aaaa hh:mm:ss")
	Procedure Procesar_Elegibilidad
	Lparameters toRes

	Local oData
	Local oIn
 
* obtenemos solo los datos
	oData = toRes.oData

*!*		For Each oIn In oData.Array

*!*			Messagebox(oIn._descripcion)

*!*		Next
	Create Cursor mwkjson (cod_sector c(3),descripcion c(40),dias_desde N(4),dias_hasta N(4),aplica N(1))
		lcResp = toRes.cRespuesta
		Do While Len(Alltrim(lcResp))>20
			lccod_sector = jsonc(lcResp,'cod_sector',0)
			lcdescripcion = jsonc(lcResp,'descripcion',0)
			lcdias_desde =  Val(jsonc(lcResp,'dias_desde',0))
			lcdias_hasta =  Val(jsonc(lcResp,'dias_hasta',0))
			lcaplica =  Val(jsonc(lcResp,'aplica',0))
			Insert Into mwkjson  (cod_sector,descripcion,dias_desde,dias_hasta,aplica );
			Values (lccod_sector,lcdescripcion,lcdias_desde,lcdias_hasta,lcaplica)
			npositem = At('}',lcResp)+1
			lcResp =Substr(lcResp ,npositem)
		Enddo
	Return .T.
	Endproc

Enddefine


**********************************************************************
** Resultado de la consulta
**********************************************************************
Define Class elegibilidad_resultado As Custom

	lOk        = .F.
	nStatus    = 0
	cTarea     = ""
	cEstado    = ""
	cMensaje   = ""
	nCantidad  = 0
	oData      = .Null.
	cRespuesta = ""

Enddefine
Function jsonc(texto,clave,npos)
lcjson = texto
lcjsonclave = '"'+Alltrim(clave)+'":'
lninicio = At(lcjsonclave,lcjson)
lcstring = Substr(lcjson,lninicio,Len(lcjson)-lninicio)
lextra = At(":",lcstring)
lcstring = Substr(lcstring,lextra+1,Len(lcstring)-lextra)
If Left(lcstring,1)='"'
	lcstring = Alltrim(Strextract(lcstring,'"','"'))
Else
	lextra = At(",",lcstring)-1
	If lextra<=0
		lextra = Len(lcstring)
	Endif
	lcstring = Alltrim(Left(lcstring,lextra ))
Endif
lcstring = Strtran(lcstring,'"','')
Return lcstring
Endfunc
