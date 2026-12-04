* Importador de padrones - Nicolás (frmpad01)
*
* Marcelo Torres, 28/03/2023 : log de actividad sobre PADCABE (dbcontrol / GraboControl).
* Marcelo Torres, 11/11/2024 : entidades 444 OSTEL activos, 650 OSTEL jubilados,
*                              712 OSPETELCO, 93 Fideicomiso telefónicos.
* 05/11/2026 : refactor a clases. Una clase plantilla abstracta (padron_importador) y una
*              subclase por cada grupo de entidades del DO CASE original. Mismo comportamiento.
*              Original resguardado en Resguardo\Prg\prg_padron_nico_20261105_144427.prg
* 05/11/2026 : IPD-5280. Entidad 948 (GASTRO): el padron se importa desde el TXT de ancho fijo de GASTRO.
*              Nuevos ganchos FechaIngresoAlta / FechaIngresoExistente / AplicarBajasFinales; por defecto
*              conservan el comportamiento anterior para el resto de las entidades.
*              Original resguardado en Resguardo\Prg\prg_padron_nico_20261105_193907.prg
* 18/11/2026 : 948 - validacion por registro: los registros con error se saltean e informan y el proceso
*              sigue (mas de 100 errores cancela). Errores graves (lAbortado) cortan sin pasivar.
*              Documento unico entre los vigentes de PadCabe. Original en Resguardo\Prg\prg_padron_nico_20261118_105324.prg
*
* Parámetros (sin cambios): loForm = formulario frmpad01, tbReturn
*   tbReturn = .T. : carga el origen y muestra el conteo (previsualización).
*   tbReturn = .F. : ejecuta la importación contra Caché.
*
* Jerarquía:
*   padron_importador          (abstracta, método plantilla Ejecutar)
*   +-- padron_100             Hominis, sin "Instituto de Previ"
*   |   +-- padron_711         Hominis, sólo "Instituto de Previ"
*   +-- padron_948             Gastronomicos (TXT de GASTRO, IPD-5280)
*   +-- padron_80              OSPSIP (DBF elegido)
*   +-- padron_982             OSPCRA
*   +-- padron_42              DOSUBA (Excel)
*   +-- padron_telefonicos     444, 650, 712, 93 (Excel, estructura DOSUBA)
*   +-- padron_462             OSDEM - Músicos (Excel)
*   +-- padron_162_163         CMQS Junín / Gerenciadora de Salud (Excel)

Parameters loForm, tbReturn

Local loImportador

loImportador = CrearImportadorPadron(loForm.cboentidad.Value)

If Vartype(loImportador) <> "O"
	Return .F.
Endif

Return loImportador.Ejecutar(loForm, tbReturn)


*!*------------------------------------------------------------------------------------------------------------------------------
Function CrearImportadorPadron(tnEntidad)
*!*------------------------------------------------------------------------------------------------------------------------------
	Local loImportador

	loImportador = .Null.

* SET STEP ON

	Do Case
	Case tnEntidad = 100
		loImportador = Createobject("padron_100")
	Case tnEntidad = 711
		loImportador = Createobject("padron_711")
	Case tnEntidad = 948
		loImportador = Createobject("padron_948")
	Case tnEntidad = 80
		loImportador = Createobject("padron_80")
	Case tnEntidad = 982
		loImportador = Createobject("padron_982")
	Case tnEntidad = 42
		loImportador = Createobject("padron_42")
	Case Inlist(tnEntidad,444,650,712,93)
		loImportador = Createobject("padron_telefonicos")
	Case tnEntidad = 462
		loImportador = Createobject("padron_462")
	Case Inlist(tnEntidad,162,163)
		loImportador = Createobject("padron_162_163")
	Endcase

	Return loImportador
Endfunc


*!*==============================================================================================================================
*!* Clase plantilla (abstracta). No se instancia directamente.
*!*==============================================================================================================================
Define Class padron_importador As Custom

	* --- Parámetros del proceso (desde el formulario)
	oForm = .Null.
	lPreview = .F.
	nEntidad = 0
	dFechaProceso = {}
	dFechaTope = {}
	cConcepto = ""
	dFecDesde = {}
	dFecHasta = {}
	cDir = ""
	cLogPlanes = ""
	oExcel = .Null.
	lAbortado = .F.                 && .T. : error grave; corta el recorrido y no se aplican las bajas finales

	* --- Comportamiento por subclase
	lRecargaEnEjecucion = .T.       && .F. : el origen sólo se carga en la previsualización (Excel)
	lGrabaOtrosDatosEnAlta = .T.    && .F. : no graba PadOtrosDatos en el alta (DOSUBA)

	* --- Fila en proceso (antes variables m* privadas)
	nNroAso = 0
	nGrupoFamiliar = 0
	cApellido = ""
	cApellidoSolo = ""
	cNombreSolo = ""
	nTipoDocumento = 0
	nDocumento = 0
	nCuil = 0
	dFecNac = {}
	cSexo = ""
	dFecIngreso = {}
	nPlan = 0
	cPlanAlternativo = ""
	cNroAfiliadoAlternativo = ""
	cPmi = ""
	cAntecedente = ""
	cTipoBeneficiario = ""
	cAf = ""
	cDomicilio = ""
	cLocalidad = ""
	cTelefono = ""
	cCodigoPostal = ""
	cProvincia = ""
	nIdPadCabe = 0
	cCampo = ""
	cContenido = ""

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure Init
		If Lower(This.Class) == "padron_importador"
			Return .F.  && clase abstracta
		Endif
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Método plantilla
	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure Ejecutar(toForm, tlPreview)
		Local lnCant

		This.oForm = toForm
		This.lPreview = tlPreview
		This.LeerParametros()

		Set Date French
		Set Century On
		Set Talk Off

		If !This.LeerPlanes()
			Return .F.
		Endif

		If tlPreview Or This.lRecargaEnEjecucion
			If !This.CargarOrigen()
				Return .F.
			Endif
		Endif

		Select padron
		lnCant = Reccount()
		Go Top

		toForm.txtreg.Value = lnCant
		toForm.txtnproc.Value = 0

		If tlPreview
			Return .T.
		Endif

		**** lID : Id del registro modificado
		**** fecingreso : la fecha de ingreso que grabamos
		**** Tarea : 1=alta,2=con cambios, 3=sin cambios, 4=baja al finalizar (948)
		Create Cursor dbcontrol (lID i, fecingreso D, Tarea N(1), documento C(30))

* SET STEP ON

		This.AplicarBajas()

		Select padron

		Do While !Eof("padron") And !This.lAbortado

* SET STEP ON

			Select padron
			toForm.txtnproc.Value = Recno("padron")

            WAIT WINDOW "Procesando registro " + TRANSFORM(Recno("padron"))+". Aguarde ..." NOWAIT 

			This.InicializarFila()
			This.MapearAfiliado()
			This.dFecIngreso = This.FechaIngresoAlta()
			This.MapearDomicilio()
			
* SET STEP ON
			
			This.ProcesarAfiliado()

			Select padron
			Skip
		Enddo

		* Error grave durante el proceso: no se aplican las bajas finales.
		If !This.lAbortado
		    IF MESSAGEBOX("A continuación se pasivan los registros no procesados. Confirma?",4+32,"Pasivar") = 6
			   This.AplicarBajasFinales()
			ENDIF 
		Endif

		This.Finalizar()

		Return !This.lAbortado
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Métodos abstractos: cada subclase los implementa
	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure CargarOrigen
		&& Deja el cursor "padron" abierto. Devuelve .F. si no se pudo cargar.
		Error "CargarOrigen no implementado en " + This.Class
	Endproc

	Procedure MapearAfiliado
		&& Carga las propiedades de la fila en proceso desde el cursor "padron".
		Error "MapearAfiliado no implementado en " + This.Class
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Ganchos con comportamiento por defecto
	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure AplicarBajas
		&& Por defecto: egreso masivo de los vigentes de la entidad antes de procesar el padrón.
		Local lnRet, lnEntidad, ldFechaProceso, ldFechaTope

		lnEntidad = This.nEntidad
		ldFechaProceso = This.dFechaProceso
		ldFechaTope = This.dFechaTope

		lnRet = SQLExec(mcon1, "Update PadCabe set fecegreso =?ldFechaProceso " + ;
			"where entidad=?lnEntidad and fecegreso =?ldFechaTope")
		If lnRet < 0
			Messagebox("ERROR de Escritura padcabe fechaegreso, Reintente", 48, "Validacion")
			Suspend
		Endif

		lnRet = SQLExec(mcon1, "Update PadVigencia set fechahasta =?ldFechaProceso " + ;
			"where IdPadCabe->entidad=?lnEntidad and fechahasta =?ldFechaTope")
		If lnRet < 0
			Messagebox("ERROR de Escritura padvigencia fechahasta, Reintente", 48, "Validacion")
			Suspend
		Endif
	Endproc

	Procedure MapearCpProvincia
		This.cCodigoPostal = padron.cp
		This.cProvincia = Alltrim(Upper(padron.provincia))
	Endproc

	Procedure NroAfiliadoAlternativoAlta
		Return ""
	Endproc

	Procedure FechaIngresoAlta
		&& Fecha de ingreso de un afiliado nuevo. Por defecto: la fecha de proceso.
		Return This.dFechaProceso
	Endproc

	Procedure FechaIngresoExistente
		&& Fecha de ingreso de un afiliado existente (mwkpadcabe posicionado). Por defecto: conserva la
		&& fecha de ingreso si se lo reactiva en la misma fecha de proceso; si no, la fecha de proceso.
		If mwkpadcabe.fecegreso = This.dFechaProceso
			Return mwkpadcabe.fecingreso
		Endif
		Return This.dFechaProceso
	Endproc

	Procedure AplicarBajasFinales
		&& Bajas despues de recorrer el padron. Por defecto no hace nada (las bajas van en AplicarBajas).
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Preparación
	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure LeerParametros
		This.nEntidad = This.oForm.cboentidad.Value
		This.dFechaProceso = This.oForm.txtProc.Value
		This.dFechaTope = This.oForm.txtTop.Value
		This.cConcepto = This.oForm.txtconcepto.Value
		This.dFecDesde = This.oForm.txtdesde.Value
		This.dFecHasta = This.oForm.txthasta.Value
		This.cDir = Addbs(Alltrim(This.oForm.edtDir.Value))
		This.cLogPlanes = ""
	Endproc

	Protected Procedure LeerPlanes
		Local lnRet

		lnRet = SQLExec(mcon1,"select * from Planes","mwkPlanes")
		If lnRet <= 0
			Messagebox("ERROR EN LA LECTURA DE PLANES",26,"ERROR")
			Do Log_errores With Error(), Message(), Message(1), Program(), Lineno()
			Return .F.
		Endif

		Return .T.
	Endproc

	Protected Procedure InicializarFila
		This.cAf = ""
		This.cTipoBeneficiario = ""
		This.nPlan = 0
		This.cPlanAlternativo = ""
		This.cNroAfiliadoAlternativo = ""
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Utilitarios de mapeo comunes
	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure LimpiarTexto(tcTexto)
		Return Upper(Alltrim(Chrtran(tcTexto, "ÑðÐ^/\'$:ñ¥·ÿº?¿!¡%&()=¨;.ª|[]{}", "###  ")))
	Endproc

	Protected Procedure NormalizarFecNac(tdFecha)
		Return Iif(Empty(tdFecha) Or tdFecha < Ctod('01/01/1900'),Ctod('01/01/1900'),tdFecha)
	Endproc

	Protected Procedure ClaveDefecto
		&& nroafil + parentesco ('**' -> '99')
		Local lcParentesco

		lcParentesco = padron.parentesco
		If lcParentesco = '**'
			lcParentesco = '99'
		Endif
		This.nNroAso = Val(Alltrim(padron.nroafil)+lcParentesco)
		This.nGrupoFamiliar = Val(Alltrim(padron.nroafil))
	Endproc

	Protected Procedure TipoDocIntercambiado
		&& Tipo de documento del origen con 3 y 4 intercambiados; > 5 -> 5.
		Local lnTipo

		lnTipo = 0
		If Val(padron.tipodoc) = 3
			lnTipo = 4
		Else
			If Val(padron.tipodoc) = 4
				lnTipo = 3
			Endif
		Endif
		If Val(padron.tipodoc) > 5
			lnTipo = 5
		Endif

		Return lnTipo
	Endproc

	Protected Procedure MapearPersonaEstandar(tnTipoDocumento, tcSexo)
		&& Apellido, documento, cuil, nacimiento y sexo para orígenes con campos
		&& apellido / tipodoc / documento / cuil / parentesco / c_fecnac.
		This.cApellidoSolo = ""
		This.cNombreSolo = ""
		This.cApellido = This.LimpiarTexto(padron.apellido)
		This.nTipoDocumento = tnTipoDocumento
		This.cPmi = ""
		This.cAntecedente = ""

		If Val(padron.documento) = 0 And padron.parentesco = '00'
			This.nDocumento = Val(Alltrim(Substr(padron.cuil,3,8)))
			This.nTipoDocumento = 4
		Else
			This.nDocumento = Val(Alltrim(padron.documento))
			* Marcelo Torres, 12/11/2024 - Las entidades 444,650,712,93 no traen Tipo de Documento
			If This.nTipoDocumento = 0
				This.nTipoDocumento = 4
			Endif
		Endif

		This.nCuil = Val(padron.cuil)
		This.dFecNac = This.NormalizarFecNac(padron.c_fecnac)
		This.cSexo = tcSexo
	Endproc

	Protected Procedure MapearDomicilio
		This.cDomicilio = Alltrim(Upper(padron.domicilio))
		This.cLocalidad = Alltrim(Upper(padron.localidad))
		This.cTelefono = Alltrim(padron.telefono)
		This.MapearCpProvincia()
	Endproc

	Protected Procedure SepararAfiliadoBarra(tcValor, tcAfiliado, tcPariente)
		&& "123456/01" -> tcAfiliado = "123456", tcPariente = "01" (por referencia)
		Local lnPos

		tcAfiliado = tcValor
		tcPariente = ""
		lnPos = At("/",tcValor)
		If lnPos > 0
			tcPariente = Right(tcValor,Len(tcValor)-lnPos)
			tcAfiliado = Left(tcValor,lnPos-1)
		Endif
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Utilitarios de carga
	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure CreaEstrucDosuba
		Use In Select("mwkDosuba")

		Create Cursor mwkDosuba (cuil C(13), apellido C(50), documento C(20), tipodoc C(1),nroafil C(20),parentesco C(2),;
			localidad C(50), seccional C(25), cp C(10),provincia C(30), domicilio C(30), telefono C(30), clave C(10), ;
			c_idepac C(25),c_fecnac D, sexo C(1), edad C(3), Obrasoc C(10), AF C(2), tipo_afi C(25), codent N(10))

		*** Documentos Dosuba: 1 LC, 2 LE, 3 pasaporte, 4 CI, 5 DNI
		Create Cursor mwkDocuDosuba (TipoDosuba N(1),TipoSG N(1), Abrevio C(3), Descrip C(30))
		Insert Into mwkDocuDosuba(TipoDosuba, TipoSG, Abrevio, Descrip) Values(1, 2, 'LC', 'LIB. CIVICA')
		Insert Into mwkDocuDosuba(TipoDosuba, TipoSG, Abrevio, Descrip) Values(2, 1, 'LE', 'LIB. DE ENROLAMIENTO')
		Insert Into mwkDocuDosuba(TipoDosuba, TipoSG, Abrevio, Descrip) Values(3, 5, 'PAS', 'PASAPORTE')
		Insert Into mwkDocuDosuba(TipoDosuba, TipoSG, Abrevio, Descrip) Values(4, 3, 'CI', 'CED. DE IDENTIDAD')
		Insert Into mwkDocuDosuba(TipoDosuba, TipoSG, Abrevio, Descrip) Values(5, 4, 'DNI', 'DOC. UNICO')
	Endproc

	Protected Procedure PasarDosubaAPadron(tcTitulo)
		&& Copia mwkDosuba al cursor "padron".
		If Used("mwkDosuba")
			Select * From mwkDosuba Into Cursor padron Readwrite
		Else
			Messagebox("No se pudieron generar datos, verifique",16,tcTitulo)
			Return .F.
		Endif

		Use In Select("mwkDosuba")

		Return .T.
	Endproc

	Protected Procedure AbrirHojaExcel(tcLibro, tvHoja)
		Local loWorkbook

		This.oExcel = Createobject("Excel.application")
		This.oExcel.Visible = .F.
		This.oExcel.DisplayAlerts = .F.
		loWorkbook = This.oExcel.Workbooks.Open(tcLibro)

		Return loWorkbook.sheets(tvHoja)
	Endproc

	Protected Procedure CerrarExcel
		This.oExcel.Quit()
		This.oExcel = .Null.
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Bajas por ausencia en el padrón (948 / 80)
	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure AplicarBajasPorAusencia
		Local lnRet, lnEntidad, ldFechaProceso, ldFechaTope

		lnEntidad = This.nEntidad
		ldFechaProceso = This.dFechaProceso
		ldFechaTope = This.dFechaTope

		Wait "BUSCANDO DATOS VIGENTES, AGUARDE ..." Window Nowait

		lnRet = SQLExec(mcon1, "select Id, Documento, NroAfiliado from PadCabe where entidad=?lnEntidad and fecegreso =?ldFechaTope","mwkPad01")
		If lnRet < 0
			Messagebox("ERROR de Lectura padcabe fechaegreso, Reintente", 48, "Validacion")
			Suspend
		Endif

		Wait "MARCANDO REGISTROS A PROCESAR, AGUARDE ..." Window Nowait

		Select a.Id,b.documento ;
			FROM mwkPad01 As a ;
			LEFT Join padron As b On a.documento = Val(b.documento) And a.nroafiliado = Val(b.cuil+b.parentesco) ;
			where b.documento Is Null ;
			INTO Cursor mwkBaja

		Select mwkBaja
		Scan All

			Wait "Pasivando registro para proceso " + Transform(mwkBaja.Id)+ ". Aguarde" Window Nowait

			lnRet = SQLExec(mcon1, "Update PadCabe set fecegreso =?ldFechaProceso " + ;
				"where ID = ?mwkBaja.ID ")
			If lnRet < 0
				Messagebox("ERROR de Escritura padcabe fechaegreso, Reintente", 48, "Validacion")
				Suspend
			Endif

			lnRet = SQLExec(mcon1, "Update PadVigencia set fechahasta =?ldFechaProceso " + ;
				"where IdPadCabe = ?mwkBaja.ID and fechahasta =?ldFechaTope")
			If lnRet < 0
				Messagebox("ERROR de Escritura padvigencia fechahasta, Reintente", 48, "Validacion")
				Suspend
			Endif

			Select mwkBaja
		Endscan
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Proceso común de un afiliado: alta o cambio
	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure ProcesarAfiliado
		Local lnRet, lnEntidad, lnNroAso, lnIdPadCabe

		lnEntidad = This.nEntidad
		lnNroAso = This.nNroAso

		lnRet = SQLExec(mcon1," select id,apeynom,cuil,documento,entidad, " + ;
			"fecegreso, fecingreso, fecnac, nroafiliado, sexo, tipodocumento,grupofamiliar, plan, pmi, antecedentes, NVL(tipobeneficiario,'') as tipobeneficiario, NVL(AFTipoAfiliacion,'') as AFTipoAfiliacion " + ;
			"from PadCabe where entidad=?lnEntidad and nroafiliado = ?lnNroAso","mwkpadcabe")
		If lnRet < 0
			This.FalloSql("ERROR de LECTURA , Reintente")
		Endif

		Select mwkpadcabe
		If Eof()
			If This.InsertarPadCabe()
				lnRet = SQLExec(mcon1," select id from PadCabe where entidad=?lnEntidad and nroafiliado = ?lnNroAso","mwkpadcabe")
				If lnRet < 0
					This.FalloSql("ERROR de LECTURA LUEGO DE GRABAR , Reintente")
				Endif
				Select mwkpadcabe
				If !Eof()
					This.nIdPadCabe = mwkpadcabe.Id
					lnIdPadCabe = This.nIdPadCabe

					This.GraboControl(lnIdPadCabe, This.dFecIngreso, 1, This.nDocumento)

					lnRet = SQLExec(mcon1," select id from PadDomicilio where idpadcabe = ?lnIdPadCabe","mwkpaddomicilio")
					If lnRet < 0
						This.FalloSql("ERROR de LECTURA EN PADDOM , Reintente")
					Endif
					Select mwkpaddomicilio
					If Eof()
						This.InsertarDomicilio()
						This.InsertarVigencia()
						This.InsertarPago()
						This.InsertarDocumento()

						If This.lGrabaOtrosDatosEnAlta
							This.InsertarOtrosDatos()
						Endif
					Else
						Messagebox("ERROR de Domicilio existente EN Afiliado nuevo de PADcabe , Reintente", 48, "Validacion")
					Endif
				Else
					This.FalloSql("ERROR de LECTURA EN cursor luego de insertar , Reintente")
				Endif
			Endif
		Else
			Select mwkpadcabe
			This.nIdPadCabe = mwkpadcabe.Id
			This.VerSiCambioDatos()
			This.ActualizarVigencia()
			This.InsertarPago()
		Endif
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure VerSiCambioDatos
		Local lnRet, llCambios, lnIdPadCabe, ldFechaProceso, ldFechaTope, ldFecHasta, lnEntidad, ;
			xid, xapeynom, xcuil, xdocumentoprincipal, xentidadagrupadora, xfecegreso, xfecingreso, ;
			xfecnac, xnroafiliado, xsexo, xtipodocumento, xgrupofamiliar, xplan, xpmi, xantecedente, ;
			xTipoBeneficiario, xAf, lcApellido, lnDocumento, lnTipoDocumento, lnCuil, ldFecNac, lcSexo, ;
			ldFecIngreso, lnGrupoFamiliar, lnPlan, lcPmi, lcAntecedente, lcTipoBeneficiario, lcAf, ;
			lcDomicilio, lcLocalidad, lcProvincia, lcTelefono, lcCodigoPostal, lnIdPadDom, lnIdPadDoc, ;
			lnIdPadOtr, lcCampo, lcContenido
		Local Array laErr[1]

		lnIdPadCabe = This.nIdPadCabe
		ldFechaProceso = This.dFechaProceso
		ldFechaTope = This.dFechaTope
		ldFecHasta = This.dFecHasta
		lnEntidad = This.nEntidad
		lnRet = 0

		This.dFecIngreso = This.FechaIngresoExistente()

		llCambios = .F.
		If This.cApellido # This.LimpiarTexto(mwkpadcabe.apeynom) ;
				or This.nDocumento # mwkpadcabe.documento ;
				or This.nTipoDocumento # mwkpadcabe.tipodocumento ;
				or This.dFecNac # mwkpadcabe.fecnac ;
				or This.cSexo # Alltrim(mwkpadcabe.sexo) ;
				or This.nGrupoFamiliar # mwkpadcabe.grupofamiliar ;
				OR This.nPlan # Nvl(mwkpadcabe.plan,0) ;
				OR This.cPmi # Alltrim(Nvl(mwkpadcabe.pmi,"")) ;
				OR This.cAntecedente # Alltrim(Nvl(mwkpadcabe.Antecedentes,"")) ;
				OR This.cTipoBeneficiario # Alltrim(Nvl(mwkpadcabe.tipobeneficiario,"")) ;
				OR This.nCuil # mwkpadcabe.cuil ;
				OR This.cAf # Nvl(mwkpadcabe.AFTipoAfiliacion,'')
			llCambios = .T.
		Endif

		lcApellido = This.cApellido
		lnDocumento = This.nDocumento
		lnTipoDocumento = This.nTipoDocumento
		lnCuil = This.nCuil
		ldFecNac = This.dFecNac
		lcSexo = This.cSexo
		ldFecIngreso = This.dFecIngreso
		lnGrupoFamiliar = This.nGrupoFamiliar
		lnPlan = This.nPlan
		lcPmi = This.cPmi
		lcAntecedente = This.cAntecedente
		lcTipoBeneficiario = This.cTipoBeneficiario
		lcAf = This.cAf

		If llCambios
			** Actualizacion de cambios y manda log lo anterior
			xid = mwkpadcabe.Id
			xapeynom = mwkpadcabe.apeynom
			xcuil = mwkpadcabe.cuil
			xdocumentoprincipal = mwkpadcabe.documento
			xentidadagrupadora = mwkpadcabe.entidad
			xfecegreso = mwkpadcabe.fecegreso
			xfecingreso = mwkpadcabe.fecingreso
			xfecnac = mwkpadcabe.fecnac
			xnroafiliado = mwkpadcabe.nroafiliado
			xsexo = mwkpadcabe.sexo
			xtipodocumento = mwkpadcabe.tipodocumento
			xgrupofamiliar = mwkpadcabe.grupofamiliar
			xplan = mwkpadcabe.plan
			xpmi = mwkpadcabe.pmi
			xantecedente = mwkpadcabe.Antecedentes
			xTipoBeneficiario = mwkpadcabe.tipobeneficiario
			xAf = mwkpadcabe.AFTipoAfiliacion

			lnRet = SQLExec(mcon1, "insert into PadCabelog set nroafiliado = ?xnroafiliado, " +;
				"apeynom =?xapeynom, documento =?xdocumentoprincipal, " +;
				"tipodocumento =?xtipodocumento, cuil =?xcuil," +;
				"entidad = ?xentidadagrupadora, fecingreso = ?xfecingreso," +;
				"fecegreso=?xfecegreso, fecnac =?xfecnac, sexo=?xsexo, idpadcabe=?xid, grupofamiliar=?xgrupofamiliar, plan=?xplan " + ;
				",fechaproceso=?ldFechaProceso,pmi = ?xpmi, antecedentes = ?xAntecedente, tipobeneficiario = ?xTipoBeneficiario, AFTipoAfiliacion = ?xAf")

			If lnRet < 1
				This.FalloSql("ERROR de ESCRITURA PADCABELOG, Reintente")
			Endif

			lnRet = SQLExec(mcon1, "Update PadCabe set apeynom =?lcApellido, " + ;
				"documento =?lnDocumento, tipodocumento =?lnTipoDocumento, cuil =?lnCuil," +;
				"entidad= ?lnEntidad, fecnac =?ldFecNac, sexo=?lcSexo, " + ;
				"fecingreso=?ldFecIngreso, fecegreso =?ldFechaTope, grupofamiliar=?lnGrupoFamiliar," +;
				"plan=?lnPlan ,pmi = ?lcPmi,antecedentes = ?lcAntecedente, tipobeneficiario = ?lcTipoBeneficiario, AFTipoAfiliacion = ?lcAf " +;
				"where id=?lnIdPadCabe ")
			If lnRet < 1
				=Aerror(laErr)
				Messagebox(laErr(3))
			Else
				This.GraboControl(lnIdPadCabe,ldFecIngreso,2,lnDocumento)
			Endif

		Else
			lnRet = SQLExec(mcon1, "Update PadCabe set fecegreso =?ldFechaTope, fecingreso=?ldFecIngreso where id=?lnIdPadCabe ")
			If lnRet < 1
				=Aerror(laErr)
				Messagebox(laErr(3))
				Select padron
			Else
				This.GraboControl(lnIdPadCabe,ldFecIngreso,3,lnDocumento)
			Endif
		Endif

		If lnRet < 0
			This.FalloSql("ERROR de ESCRITURA PADCABE, Reintente")
		Endif

		***--> Domicilio
		lcDomicilio = This.cDomicilio
		lcLocalidad = This.cLocalidad
		lcProvincia = This.cProvincia
		lcTelefono = This.cTelefono
		lcCodigoPostal = This.cCodigoPostal

		lnRet = SQLExec(mcon1," select * from PadDomicilio where idpadcabe = ?lnIdPadCabe","mwkpaddom")
		If lnRet < 0
			This.FalloSql("ERROR de LECTURA EN PADDOM. " + Chr(10) + "Registro PADRON : " + Transform(Recno("Padron")) + Chr(10) +" Reintente")
		Endif
		Select mwkpaddom
		Do While !Eof()
			If mwkpaddom.fechahasta = ldFechaTope
				lnIdPadDom = mwkpaddom.Id

				If mwkpaddom.domicilio # lcDomicilio Or mwkpaddom.localidad # lcLocalidad Or mwkpaddom.codigo # lcCodigoPostal ;
						or mwkpaddom.provincia # lcProvincia Or mwkpaddom.telefono # lcTelefono

					lnRet = SQLExec(mcon1, "insert into PadDomicilio set idpadcabe = ?lnIdPadCabe, " + ;
						"domicilio=?lcDomicilio, localidad=?lcLocalidad, provincia=?lcProvincia, " + ;
						"telefono=?lcTelefono, codigo=?lcCodigoPostal, fechadesde =?ldFechaProceso, " + ;
						"fechahasta=?ldFechaTope " )
					If lnRet < 0
						This.FalloSql("ERROR de ACTUALIZACION PADDOM, Reintente")
					Endif
					** Actualizar domicilio con fecha hasta
					lnRet = SQLExec(mcon1, "update PadDomicilio set fechahasta=?ldFechaProceso where id =?lnIdPadDom")
				Endif
				If lnRet < 0
					This.FalloSql("ERROR de ACTUALIZACION PADDOM, Reintente")
				Endif
			Endif
			Select mwkpaddom
			Skip
		Enddo

		***--> Documento
		lnRet = SQLExec(mcon1," select * from PadDocumentos where idpadcabe = ?lnIdPadCabe","mwkpaddoc")
		If lnRet < 0
			This.FalloSql("ERROR de LECTURA EN PADDOC , Reintente")
		Endif
		Select mwkpaddoc
		Do While !Eof()
			If mwkpaddoc.fechahasta = ldFechaTope
				lnIdPadDoc = mwkpaddoc.Id
				If mwkpaddoc.documento # lnDocumento Or mwkpaddoc.tipodocumento # lnTipoDocumento
					This.InsertarDocumento()
					lnRet = SQLExec(mcon1, "update PadDocumentos set fechahasta=?ldFechaProceso where id =?lnIdPadDoc")
				Endif
				If lnRet < 0
					This.FalloSql("ERROR de ACTUALIZACION PADDOC, Reintente")
				Endif
			Endif
			Select mwkpaddoc
			Skip
		Enddo

		***--> Otros Datos EMERGENCIA y SECCIONAL
		This.RenovarOtroDato("EMERGENCIA")
		This.RenovarOtroDato("SECCIONAL")

		***--> Otros Datos AF
		If Type('padron.AF') <> 'U'
			This.cCampo = "AF"
			This.cContenido = Alltrim(padron.AF)

			lnRet = SQLExec(mcon1," select * from PadOtrosDatos where idpadcabe = ?lnIdPadCabe and Trim(campo) = 'AF'","mwkpadotr")
			If lnRet < 0
				This.FalloSql("ERROR de LECTURA EN PADOTROSDATOS , Reintente")
			Endif
			If Reccount("mwkpadotr") > 0
				Select mwkpadotr
				Do While !Eof()
					If mwkpadotr.campo = "AF"
						If mwkpadotr.fechahasta = ldFechaTope
							lnIdPadOtr = mwkpadotr.Id
							If Alltrim(mwkpadotr.contenido) # This.cContenido
								This.InsertarOtrosDatos()
								lnRet = SQLExec(mcon1, "update PadOtrosDatos set fechahasta=?ldFechaProceso where id =?lnIdPadOtr")
							Endif
							If lnRet < 0
								This.FalloSql("ERROR de ACTUALIZACION PADOTROSDATOS, Reintente")
							Endif
						Endif
					Endif
					Select mwkpadotr
					Skip
				Enddo
			Else
				This.cCampo = "AF"
				This.cContenido = padron.AF
				lcCampo = This.cCampo
				lcContenido = This.cContenido
				lnRet = SQLExec(mcon1, "insert into PadOtrosDatos set idpadcabe = ?lnIdPadCabe, " + ;
					" campo=?lcCampo, contenido=?lcContenido, fechadesde =?ldFechaProceso, " + ;
					"fechahasta=?ldFecHasta " )
				If lnRet < 0
					This.FalloSql("ERROR de ESCRITURA PADOTROSDATOS (AF), Reintente")
				Endif
			Endif
		Endif

		Return .T.
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure RenovarOtroDato(tcCampo)
		&& Cierra y vuelve a grabar PadOtrosDatos (EMERGENCIA / SECCIONAL) si cambió el contenido.
		Local lnRet, lnIdPadCabe, ldFechaProceso, ldFechaTope, lnIdPadOtr

		If Type("padron." + tcCampo) = 'U'
			Return
		Endif

		lnIdPadCabe = This.nIdPadCabe
		ldFechaProceso = This.dFechaProceso
		ldFechaTope = This.dFechaTope
		lnRet = 0

		This.cCampo = tcCampo
		This.cContenido = Alltrim(Evaluate("padron." + tcCampo))

		lnRet = SQLExec(mcon1," select * from PadOtrosDatos where idpadcabe = ?lnIdPadCabe","mwkpadotr")
		If lnRet < 0
			This.FalloSql("ERROR de LECTURA EN PADOTROSDATOS , Reintente")
		Endif
		Select mwkpadotr
		Do While !Eof()
			If mwkpadotr.campo = tcCampo
				If mwkpadotr.fechahasta = ldFechaTope
					lnIdPadOtr = mwkpadotr.Id
					If Alltrim(mwkpadotr.contenido) # This.cContenido
						This.InsertarOtrosDatos()
						lnRet = SQLExec(mcon1, "update PadOtrosDatos set fechahasta=?ldFechaProceso where id =?lnIdPadOtr")
					Endif
					If lnRet < 0
						This.FalloSql("ERROR de ACTUALIZACION PADOTROSDATOS, Reintente")
					Endif
				Endif
			Endif
			Select mwkpadotr
			Skip
		Enddo
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure ActualizarVigencia
		Local lnRet, lnIdPadCabe, ldFechaProceso, ldFechaTope, lnIdPadVigencia, llUpdate

		lnIdPadCabe = This.nIdPadCabe
		ldFechaProceso = This.dFechaProceso
		ldFechaTope = This.dFechaTope

		lnRet = SQLExec(mcon1," select * from Padvigencia where idpadcabe = ?lnIdPadCabe","mwkpadvigencia")
		If lnRet < 0
			This.FalloSql("ERROR de LECTURA EN PADVigencia , Reintente")
		Endif

		Select mwkpadvigencia
		If !Eof()
			llUpdate = .F.
			Do While !Eof()
				If mwkpadvigencia.fechahasta = ldFechaTope Or mwkpadvigencia.fechahasta = ldFechaProceso
					lnIdPadVigencia = mwkpadvigencia.Id
					llUpdate = .T.
					Exit
				Endif
				Select mwkpadvigencia
				Skip
			Enddo
			If llUpdate
				lnRet = SQLExec(mcon1, "update Padvigencia set fechahasta=?ldFechaTope where id =?lnIdPadVigencia")
				If lnRet < 0
					This.FalloSql("ERROR de Actualizacion EN PADVigencia , Reintente")
				Endif
			Else
				This.InsertarVigencia()
			Endif
		Else
			This.InsertarVigencia()
		Endif

		Return .T.
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure InsertarPago
		Local lnRet, lnIdPadCabe, lcConcepto, ldFecDesde, ldFecHasta

		lnIdPadCabe = This.nIdPadCabe
		lcConcepto = This.cConcepto
		ldFecDesde = IIF(EMPTY(This.dFecDesde),This.dFechaProceso, This.dFecDesde) 
		ldFecHasta = This.dFecHasta

		lnRet = SQLExec(mcon1, "insert into Padpagos set idpadcabe = ?lnIdPadCabe, " + ;
			"concepto=?lcConcepto, fechadesde=?ldFecDesde, fechahasta=?ldFecHasta ")
		If lnRet < 0
			This.FalloSql("ERROR de ESCRITURA PADPAGOS, Reintente")
		Endif

		Return Iif(lnRet<0,.F.,.T.)
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure InsertarDocumento
		Local lnRet, lnIdPadCabe, lnTipoDocumento, lnDocumento, ldFechaProceso, ldFecHasta

		lnIdPadCabe = This.nIdPadCabe
		lnTipoDocumento = This.nTipoDocumento
		lnDocumento = This.nDocumento
		ldFechaProceso = This.dFechaProceso
		ldFecHasta = This.dFecHasta

		lnRet = SQLExec(mcon1, "insert into Paddocumentos set idpadcabe = ?lnIdPadCabe, " + ;
			" tipodocumento=?lnTipoDocumento, documento=?lnDocumento, fechadesde =?ldFechaProceso, " + ;
			"fechahasta=?ldFecHasta " )
		If lnRet < 0
			This.FalloSql("ERROR de ESCRITURA PADDOCUMENTOS, Reintente")
		Endif

		Return Iif(lnRet<0,.F.,.T.)
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure InsertarOtrosDatos
		&& Graba en PadOtrosDatos cada campo presente en el origen: OBRASOC, EMERGENCIA, SECCIONAL, AF.
		Local lnRet, lnI, lcCampo, lcContenido, lnIdPadCabe, ldFechaProceso, ldFecHasta

		lnIdPadCabe = This.nIdPadCabe
		ldFechaProceso = This.dFechaProceso
		ldFecHasta = This.dFecHasta
		lnRet = 0

		For lnI = 1 To 4
			lcCampo = Getwordnum("OBRASOC,EMERGENCIA,SECCIONAL,AF", lnI, ",")
			If Type("padron." + lcCampo) <> 'U'
				This.cCampo = lcCampo
				This.cContenido = Evaluate("padron." + lcCampo)
				lcContenido = This.cContenido
				lnRet = SQLExec(mcon1, "insert into PadOtrosDatos set idpadcabe = ?lnIdPadCabe, " + ;
					" campo=?lcCampo, contenido=?lcContenido, fechadesde =?ldFechaProceso, " + ;
					"fechahasta=?ldFecHasta " )
				If lnRet < 0
					This.FalloSql("ERROR de ESCRITURA PADOtrosDatos, Reintente")
				Endif
			Else
				lnRet = 0
			Endif
		Endfor

		Return Iif(lnRet<0,.F.,.T.)
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure InsertarDomicilio
		Local lnRet, lnIdPadCabe, lcDomicilio, lcLocalidad, lcProvincia, lcTelefono, lcCodigoPostal, ;
			ldFechaProceso, ldFechaTope

		lnIdPadCabe = This.nIdPadCabe
		lcDomicilio = This.cDomicilio
		lcLocalidad = This.cLocalidad
		lcProvincia = This.cProvincia
		lcTelefono = This.cTelefono
		lcCodigoPostal = This.cCodigoPostal
		ldFechaProceso = This.dFechaProceso
		ldFechaTope = This.dFechaTope

		lnRet = SQLExec(mcon1, "insert into PadDomicilio set idpadcabe = ?lnIdPadCabe, " + ;
			"domicilio=?lcDomicilio, localidad=?lcLocalidad, provincia=?lcProvincia, " + ;
			"telefono=?lcTelefono, codigo=?lcCodigoPostal, fechadesde =?ldFechaProceso, " + ;
			"fechahasta=?ldFechaTope " )
		If lnRet < 0
			This.FalloSql("ERROR de ESCRITURA PADDOM, Reintente")
		Endif

		Return Iif(lnRet<0,.F.,.T.)
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure InsertarVigencia
		Local lnRet, lnIdPadCabe, ldFechaProceso, ldFechaTope

		lnIdPadCabe = This.nIdPadCabe
		ldFechaProceso = This.dFechaProceso
		ldFechaTope = This.dFechaTope

		lnRet = SQLExec(mcon1, "insert into Padvigencia set idpadcabe = ?lnIdPadCabe, " + ;
			"fechadesde=?ldFechaProceso, fechahasta=?ldFechaTope ")
		If lnRet < 0
			This.FalloSql("ERROR de ESCRITURA PADVIGENCIAS, Reintente")
		Endif

		Return Iif(lnRet<0,.F.,.T.)
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure InsertarPadCabe
		Local lnRet, lcAfiAlt, lnNroAso, lcApellido, lnDocumento, lnTipoDocumento, lnCuil, lnEntidad, ;
			ldFecIngreso, ldFechaTope, ldFecNac, lcSexo, lcApellidoSolo, lcNombreSolo, lnGrupoFamiliar, ;
			lnPlan, lcPlanAlternativo, lcNroAfiliadoAlternativo, lcPmi, lcAntecedente, lcTipoBeneficiario, lcAf

		lcAfiAlt = This.NroAfiliadoAlternativoAlta()
		lnNroAso = This.nNroAso
		lcApellido = This.cApellido
		lnDocumento = This.nDocumento
		lnTipoDocumento = This.nTipoDocumento
		lnCuil = This.nCuil
		lnEntidad = This.nEntidad
		ldFecIngreso = This.dFecIngreso
		ldFechaTope = This.dFechaTope
		ldFecNac = This.dFecNac
		lcSexo = This.cSexo
		lcApellidoSolo = This.cApellidoSolo
		lcNombreSolo = This.cNombreSolo
		lnGrupoFamiliar = This.nGrupoFamiliar
		lnPlan = This.nPlan
		lcPlanAlternativo = This.cPlanAlternativo
		lcNroAfiliadoAlternativo = This.cNroAfiliadoAlternativo
		lcPmi = This.cPmi
		lcAntecedente = This.cAntecedente
		lcTipoBeneficiario = This.cTipoBeneficiario
		lcAf = This.cAf

		* OJO: nroafiliadoalternativo se asigna dos veces (se conserva tal cual estaba).
		lnRet = SQLExec(mcon1, "insert into PadCabe set nroafiliado = ?lnNroAso, " + ;
			"apeynom =?lcApellido, documento=?lnDocumento, tipodocumento =?lnTipoDocumento, " + ;
			"cuil =?lnCuil, entidad=?lnEntidad, fecingreso = ?ldFecIngreso," + ;
			"fecegreso=?ldFechaTope, fecnac =?ldFecNac, sexo=?lcSexo, apellido=?lcApellidoSolo," + ;
			"nombre=?lcNombreSolo, grupofamiliar=?lnGrupoFamiliar, plan=?lnPlan ," +;
			"planalternativo=?lcPlanAlternativo, nroafiliadoalternativo=?lcNroAfiliadoAlternativo," +;
			"pmi = ?lcPmi,antecedentes = ?lcAntecedente,nroafiliadoalternativo = ?lcAfiAlt, " +;
			"tipobeneficiario = ?lcTipoBeneficiario, AFTipoAfiliacion = ?lcAf ")
		If lnRet < 0
			This.FalloSql("ERROR de ESCRITURA PADCABE, Reintente")
		Endif

		Return Iif(lnRet<0,.F.,.T.)
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* dbcontrol (lID I, fecingreso D, Tarea N(1), documento C(30))
	*!* Tarea: 1=insert, 2=con modificacion, 3=sin modificacion
	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure GraboControl(tnID, tdFecha, tnTarea, tvDocumento)
		Select dbcontrol
		Append Blank

		Replace lID With tnID, ;
			fecingreso With tdFecha, ;
			Tarea With tnTarea, ;
			documento With Iif(Vartype(tvDocumento) = "C",tvDocumento,Alltrim(Str(tvDocumento)))

		Select padron
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure FalloSql(tcMensaje)
		Messagebox(tcMensaje, 48, "Validacion")
		Select padron
		? Recno()
		Suspend
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure Finalizar
		Local lcTxtPlanes, lcTemp, loShell

		Use In Select("padron")
		Use In Select("mwkPadVigencia")
		Use In Select("mwkPadotr")
		Use In Select("mwkPaddoc")
		Use In Select("mwkPaddom")
		Use In Select("mwkpadcabe")
		Use In Select("PadronAux")
		Use In Select("mwkAbreviaPlan")
		Use In Select("mwkDocuDosuba")

		** ----------------- Log con Planes que no se encontraron
		If Trim(This.cLogPlanes) <> ""
			lcTxtPlanes = "c:\temp\TxtPlanes"+Ttoc(Datetime(),1)+".txt"
			Strtofile("Los siguientes datos no se encontraron en la tabla PLANES : " + Chr(10) + This.cLogPlanes, lcTxtPlanes)

			loShell = Createobject("Shell.Application")
			loShell.ShellExecute("notepad.exe", lcTxtPlanes, "", "open", 1)
		Endif

		** ---------------- dbcontrol a CSV
		lcTemp = "c:\temp\controlpadron_"+Dtos(This.dFechaProceso)+".csv"

		Select dbcontrol
		Copy To (lcTemp) Type Csv

		This.MostrarFin(lcTemp)

		Use In Select("dbcontrol")
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MostrarFin(tcCsv)
		Local lcTemp

		lcTemp = tcCsv
		If File(lcTemp)
			Messagebox("FIN DEL PROCESO." + Chr(10)+Chr(10) + "Se generó el archivo" + Chr(10)+ lcTemp+ Chr(10) + "Para control." ,64,"AVISO DEL SISTEMA !!!")
		Else
			Messagebox("FIN DEL PROCESO." + Chr(10) + "No se generó archivo de control." ,64,"AVISO DEL SISTEMA !!!")
		Endif
	Endproc

Enddefine


*!*==============================================================================================================================
*!* 100 - Hominis (sin "Instituto de Previ"). Origen: Pad.dbf
*!*==============================================================================================================================
Define Class padron_100 As padron_importador

	lInstitutoPrevision = .F.   && .T. en padron_711

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure CargarOrigen
		Local lcBus, lnLen

		lcBus = "Instituto de Previ"
		lnLen = Len(lcBus)

		Use In Select("padronAux")
		Select 0
		Use (This.cDir + "Pad.Dbf") Alias padronAux

		*!* 08/01/2016 - Gustavo Fittipaldi
		* El Set Filter no es redundante: SELECT-SQL compara con SET ANSI y el filtro con SET EXACT.
		If This.lInstitutoPrevision
			Select * From padronAux Where Left(Alltrim(grupo__cor),lnLen) = lcBus Into Cursor padron Readwrite
			Select padron
			Set Filter To Left(Alltrim(grupo__cor),lnLen) = lcBus
		Else
			Select * From padronAux Where Left(Alltrim(grupo__cor),lnLen) <> lcBus Into Cursor padron Readwrite
			Select padron
			Set Filter To Left(Alltrim(grupo__cor),lnLen) <> lcBus
		Endif
		Go Top

		Return .T.
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MapearAfiliado
		Local ldFechaNaci

		This.nNroAso = Val(Substr(padron.afiliado,1,7)+Substr(padron.afiliado,9,5))
		This.nGrupoFamiliar = Val(Substr(padron.afiliado,1,7))

		This.cApellidoSolo = This.LimpiarTexto(padron.apellidos)
		This.cNombreSolo = This.LimpiarTexto(padron.nombres)
		This.cApellido = This.cApellidoSolo + ' ' + This.cNombreSolo

		This.nTipoDocumento = 8
		Do Case
		Case padron.tipo = 'DNI'
			This.nTipoDocumento = 4
		Case padron.tipo = 'CI '
			This.nTipoDocumento = 3
		Case padron.tipo = 'LC '
			This.nTipoDocumento = 2
		Case padron.tipo = 'LE '
			This.nTipoDocumento = 1
		Case padron.tipo = 'PSP'
			This.nTipoDocumento = 5
		Case padron.tipo = 'OT.'
			This.nTipoDocumento = 8
		Endcase

		If (padron.documento) = 0
			This.nDocumento = Val(Alltrim(Substr(padron.cuit,4,8)))
			This.nTipoDocumento = 4
		Else
			This.nDocumento = padron.documento
		Endif

		This.nCuil = Val(Substr(padron.cuit,1,2)+Substr(padron.cuit,4,8)+Substr(padron.cuit,13,1))
		ldFechaNaci = Ctod(Substr(padron.fecha_naci,9,2)+'/'+Substr(padron.fecha_naci,6,2)+'/'+Substr(padron.fecha_naci,1,4))
		This.dFecNac = This.NormalizarFecNac(ldFechaNaci)
		This.cSexo = Alltrim(padron.sexo)

		This.cPmi = Alltrim(padron.pmi)
		This.cAntecedente = Alltrim(padron.antecedent)

		This.nPlan = This.BuscarPlan(Alltrim(padron.plan))

		If !Empty(Alltrim(padron.grupo__cor))
			This.cPlanAlternativo = Alltrim(padron.grupo__cor)
		Endif
		If !Empty(Alltrim(padron.codigo_alt))
			This.cNroAfiliadoAlternativo = Alltrim(padron.codigo_alt)
		Endif
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MapearCpProvincia
		If Type("padron.codigo_pos") = "C"
			This.cCodigoPostal = Alltrim(padron.codigo_pos)
		Else
			This.cCodigoPostal = Str(padron.codigo_pos,4,0)
		Endif
		This.cProvincia = ' '
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure BuscarPlan(tcEntAbrevia)
		&& Busca el plan por AbreviaEnt, luego DescripEnt, luego contenido en Descripcion (Carolina, 06/06/2023).
		&& Si no aparece lo agrega a cLogPlanes.
		Local lnPlan

		lnPlan = 0

		Select * From mwkPlanes Where AbreviaEnt = tcEntAbrevia Into Cursor mwkAbreviaPlan
		If Reccount("mwkAbreviaPlan") = 0
			Select * From mwkPlanes Where DescripEnt = tcEntAbrevia Into Cursor mwkAbreviaPlan
		Endif
		If Reccount("mwkAbreviaPlan") = 0
			Select * From mwkPlanes Where tcEntAbrevia $ mwkPlanes.Descripcion Into Cursor mwkAbreviaPlan
		Endif

		If Reccount("mwkAbreviaPlan") > 0
			lnPlan = Val(Alltrim(mwkAbreviaPlan.Abreviatura))
		Else
			If !(At(tcEntAbrevia, This.cLogPlanes) > 0)
				This.cLogPlanes = This.cLogPlanes + tcEntAbrevia + "," + Chr(13)
			Endif
		Endif

		Return lnPlan
	Endproc

Enddefine


*!*==============================================================================================================================
*!* 711 - Hominis (sólo "Instituto de Previ"). Igual a 100 salvo el filtro.
*!*==============================================================================================================================
Define Class padron_711 As padron_100

	lInstitutoPrevision = .T.

Enddefine


*!*==============================================================================================================================
*!* 948 - Gastronomicos. Origen: TXT de ancho fijo de GASTRO (ben-grp-*.txt). IPD-5280
*!*==============================================================================================================================
Define Class padron_948 As padron_importador

	* IPD-5280 (05/11/2026): el padron de GASTRO llega en un TXT de ancho fijo (ben-grp-*.txt, UTF-8).
	*   - Cada afiliado procesado queda con fecingreso = fecha del servidor (dHoy).
	*   - Ya no se pasiva al comienzo: al finalizar se pasivan (fecegreso = dHoy) los vigentes de la
	*     entidad (fecegreso = 2100-01-01) cuya fecingreso <> dHoy, y se cierra su vigencia.
	* 18/11/2026: validacion por registro (antes un solo error cancelaba todo el lote).
	*   - Registro con error: se saltea y se informa en el log. Si trae documento valido NO se pasiva
	*     (queda como esta en la base); sin documento, o con CUIL/linea danados, se pasiva como ausente.
	*   - Mas de nMaxErrores registros con error: error grave, se cancela sin escribir nada.
	*   - Documento repetido en el archivo: se procesa solo la ultima linea con ese documento.
	*   - Clave CUIL+parentesco repetida en el archivo: se procesan todas (queda la ultima) y se informa.
	*   - Antes de procesar: el documento debe ser unico entre los vigentes de la entidad en PadCabe;
	*     si se repite queda el Id mas alto y se pasivan los demas.
	*   - Error grave durante el proceso (SQL o VFP): se corta, NO se pasiva y se informa lote incompleto.

	dHoy = {}          && fecha del servidor (sp_busco_fecha_serv)
	nMaxErrores = 100  && registros con error tolerados; con mas se cancela el proceso
	nBajas = 0
	nBajasDuplicados = 0
	nNoPasivados = 0   && vigentes ausentes que no se pasivan por tener un registro salteado con su documento
	cLogErrores = ""
	cLogRepetidos = ""
	cArchivoLog = ""
	cMotivoAborto = ""
	nLineasLeidas = 0
	nSalteados = 0
	nProtegidos = 0
	nDocRepetidos = 0
	nClavesRepetidas = 0

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Layout del TXT (posiciones desde 1, ancho fijo, despues de convertir UTF-8 -> ANSI):
	*!*   CUIL 1-13 (99-99999999-9) | Parentesco 14-16 | Beneficiario 18-42 | Edad 43-45 | Tipo doc 47-48 |
	*!*   Documento 50-58 | Sexo 67-70 (Masc/Feme) | Seccional 93-112 | Localidad 114-141 | Cod.Pos 142-148 |
	*!*   Tipo beneficiario 150-175 | AF 176-177 | Nacimiento 179-186 (AAAAMMDD)
	*!* Se ignoran: linea de vigencia, U.PER., parentesco en texto, Per.Ini y Discapacidad.
	*!* El cursor "padron" conserva la estructura de gastro.dbf (mas LINEA: numero de linea del TXT).
	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure CargarOrigen
		Local lcFile, lnHandle, lcLinea, lnLinea, llHeader, llGrave, lcCuil, lcPar, lcDoc, lcSexo, lcAf, ;
			lcNac, ldNac, lcObraSoc, lcTipoDoc, lcError, lnAnio, lnMes, lnDia, llProtegido

		lcFile = Left(This.cDir, Len(This.cDir) - 1)
		This.cLogErrores = ""
		This.cLogRepetidos = ""
		This.cArchivoLog = ""
		This.cMotivoAborto = ""
		This.nLineasLeidas = 0
		This.nSalteados = 0
		This.nProtegidos = 0
		This.nDocRepetidos = 0
		This.nClavesRepetidas = 0
		lnLinea = 0
		llHeader = .F.
		llGrave = .F.

		If Upper(Justext(lcFile)) <> "TXT" Or !File(lcFile)
			Messagebox("Seleccione el archivo TXT del padron de GASTRO.", 48, "Padron 948")
			Return .F.
		Endif

		If This.dFechaTope <> Date(2100,1,1)
			Messagebox("ERROR GRAVE: la fecha tope debe ser 01/01/2100 para el padron de GASTRO." + Chr(13) + ;
				"No se proceso el padron.", 16, "Padron 948")
			Return .F.
		Endif

		This.dHoy = sp_busco_fecha_serv("DD")
		If Vartype(This.dHoy) <> "D" Or Empty(This.dHoy)
			Messagebox("ERROR GRAVE: no se pudo obtener la fecha del servidor." + Chr(13) + ;
				"No se proceso el padron.", 16, "Padron 948")
			Return .F.
		Endif

		Use In Select("padron")
		Create Cursor padron (CUIL C(11), APELLIDO C(50), DOCUMENTO C(9), TIPODOC C(1), NROAFIL C(9), PARENTESCO C(3), ;
			LOCALIDAD C(50), SECCIONAL C(50), CP C(6), PROVINCIA C(30), DOMICILIO C(30), TELEFONO C(20), CLAVE C(11), ;
			C_IDEPAC C(22), C_FECNAC D, SEXO L, EDAD N(10), OBRASOC C(10), AF C(2), TIPO_AFI C(50), LINEA N(8))

		* Documentos de registros salteados que no se pasivan al final
		Use In Select("mwkProt948")
		Create Cursor mwkProt948 (DOCUMENTO N(12))

		lnHandle = Fopen(lcFile, 0)
		If lnHandle < 0
			Messagebox("ERROR GRAVE: no se pudo abrir el archivo:" + Chr(13) + lcFile, 16, "Padron 948")
			Return .F.
		Endif

		Wait "LEYENDO PADRON TXT, AGUARDE ..." Window Nowait

		Do While !Feof(lnHandle)
			lcLinea = Fgets(lnHandle, 8192)
			lnLinea = lnLinea + 1

			* --- Encabezado: debe aparecer en las primeras lineas y coincidir con el layout
			If !llHeader
				If Left(lcLinea, 12) == "BENEFICIARIO"
					If Substr(lcLinea, 67, 4) == "SEXO" And Substr(lcLinea, 93, 9) == "SECCIONAL" ;
							And Substr(lcLinea, 114, 9) == "LOCALIDAD" And Substr(lcLinea, 142, 7) == "COD.POS" ;
							And Substr(lcLinea, 150, 17) == "TIPO BENEFICIARIO" And Substr(lcLinea, 176, 2) == "AF" ;
							And Substr(lcLinea, 179, 10) == "Nacimiento"
						llHeader = .T.
						Loop
					Endif
					This.AgregarError(lnLinea, "el encabezado no coincide con el layout esperado")
					llGrave = .T.
					Exit
				Endif
				If lnLinea >= 10
					This.AgregarError(lnLinea, "no se encontro el encabezado en las primeras 10 lineas")
					llGrave = .T.
					Exit
				Endif
				Loop
			Endif

			If Empty(lcLinea)
				Loop
			Endif

			This.nLineasLeidas = This.nLineasLeidas + 1
			lcLinea = Strconv(lcLinea, 11)   && UTF-8 -> ANSI
			lcError = ""

			lcCuil = Substr(lcLinea, 1, 13)
			lcPar = Alltrim(Substr(lcLinea, 14, 3))
			lcDoc = Alltrim(Substr(lcLinea, 50, 9))
			lcSexo = Upper(Substr(lcLinea, 67, 4))
			lcAf = Upper(Substr(lcLinea, 176, 2))
			lcNac = Alltrim(Chrtran(Substr(lcLinea, 179, 8), "?", ""))   && "?" = sin dato: igual que vacio

			Do Case
			Case Len(lcLinea) < 186
				lcError = "linea incompleta (" + Transform(Len(lcLinea)) + " caracteres)"
			Case !This.CuilValido(lcCuil)
				lcError = "CUIL con formato invalido"
			Case !This.SoloDigitos(lcPar) Or Len(lcPar) > 2
				lcError = "parentesco invalido"
			Case !Empty(lcDoc) And !This.SoloDigitos(lcDoc)
				lcError = "documento invalido"
			Case Val(lcDoc) = 0 And Val(lcPar) > 0
				* El titular sin documento lo toma del CUIL (MapearPersonaEstandar); el familiar no tiene de donde.
				lcError = "familiar sin documento"
			Case !Inlist(lcSexo, "MASC", "FEME")
				lcError = "sexo invalido"
			Case !Inlist(lcAf, "OU", "OS", "UT", "NO", "MO", "PS")
				lcError = "AF desconocido [" + lcAf + "]"
			Case !Empty(lcNac) And (!This.SoloDigitos(lcNac) Or Len(lcNac) <> 8)
				lcError = "fecha de nacimiento invalida"
			Endcase

			* Nacimiento vacio: queda vacio y NormalizarFecNac lo graba como 01/01/1900 (regla existente).
			ldNac = {}
			If Empty(lcError) And !Empty(lcNac)
				lnAnio = Val(Left(lcNac, 4))
				lnMes = Val(Substr(lcNac, 5, 2))
				lnDia = Val(Right(lcNac, 2))
				If Between(lnAnio, 1850, Year(This.dHoy)) And Between(lnMes, 1, 12) And Between(lnDia, 1, 31)
					ldNac = Date(lnAnio, lnMes, 1) + lnDia - 1
					If Day(ldNac) <> lnDia Or ldNac > This.dHoy
						ldNac = {}
					Endif
				Endif
				If Empty(ldNac)
					lcError = "fecha de nacimiento invalida"
				Endif
			Endif

			If !Empty(lcError)
				* Registro salteado. Con linea completa, CUIL valido y documento valido se lo protege: queda como esta
				* en la base y no se pasiva. Sin documento (o danado) se pasiva al final como cualquier ausente.
				llProtegido = Len(lcLinea) >= 186 And This.CuilValido(lcCuil) And This.SoloDigitos(lcDoc) And Val(lcDoc) > 0
				This.nSalteados = This.nSalteados + 1
				If llProtegido
					Insert Into mwkProt948 (DOCUMENTO) Values (Val(lcDoc))
					This.nProtegidos = This.nProtegidos + 1
					This.AgregarError(lnLinea, lcError + " - se saltea; NO se pasiva")
				Else
					This.AgregarError(lnLinea, lcError + " - se saltea; se pasiva si estaba vigente")
				Endif
				If This.nSalteados > This.nMaxErrores
					This.AgregarError(0, "mas de " + Transform(This.nMaxErrores) + " registros con error: se cancela el proceso")
					llGrave = .T.
					Exit
				Endif
				Loop
			Endif

			lcObraSoc = Iif(Inlist(lcAf, "MO", "PS"), "GASMBA", "GASTRO")

			* Tipo de documento: codigo del sistema (4 DNI, 1 LE, 2 LC, 3 CI, 5 pasaporte). Cualquier otro: DNI.
			Do Case
			Case Upper(Alltrim(Substr(lcLinea, 47, 2))) == "LE"
				lcTipoDoc = "1"
			Case Upper(Alltrim(Substr(lcLinea, 47, 2))) == "LC"
				lcTipoDoc = "2"
			Case Upper(Alltrim(Substr(lcLinea, 47, 2))) == "CI"
				lcTipoDoc = "3"
			Case Inlist(Upper(Alltrim(Substr(lcLinea, 47, 2))), "PA", "PS")
				lcTipoDoc = "5"
			Otherwise
				lcTipoDoc = "4"
			Endcase

			* Nombre: el TXT trae "APELLIDO, NOMBRE" y se graba tal cual, con la coma (ApeyNom = APELLIDO, NOMBRE). 27/11/2026
			Insert Into padron (CUIL, APELLIDO, DOCUMENTO, TIPODOC, NROAFIL, PARENTESCO, LOCALIDAD, SECCIONAL, CP, ;
				C_IDEPAC, C_FECNAC, SEXO, EDAD, OBRASOC, AF, TIPO_AFI, LINEA) ;
				Values (Chrtran(lcCuil, "-", ""), Alltrim(Substr(lcLinea, 18, 25)), Padl(lcDoc, 8, "0"), lcTipoDoc, ;
				Padl(lcDoc, 8, "0"), Padl(lcPar, 2, "0"), Upper(Alltrim(Substr(lcLinea, 114, 28))), ;
				Alltrim(Substr(lcLinea, 93, 20)), Alltrim(Substr(lcLinea, 142, 7)), "6" + Left(Chrtran(lcCuil, "-", ""), 10), ;
				ldNac, (lcSexo == "MASC"), Val(Substr(lcLinea, 43, 3)), lcObraSoc, lcAf, Alltrim(Substr(lcLinea, 150, 26)), lnLinea)
		Enddo

		=Fclose(lnHandle)
		Wait Clear

		If !llGrave And !llHeader
			This.AgregarError(lnLinea, "archivo sin encabezado")
			llGrave = .T.
		Endif

		If !llGrave And Reccount("padron") = 0
			This.AgregarError(lnLinea, "el archivo no tiene afiliados validos")
			llGrave = .T.
		Endif

		If llGrave
			Use In Select("padron")
			Use In Select("mwkProt948")
			This.InformarErrores(lcFile)
			Return .F.
		Endif

		This.DepurarRepetidos()
		This.GrabarLog(lcFile)

		Select padron
		Go Top

		If This.lPreview
			This.MostrarResumenPrevio()
		Endif

		Return .T.
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Lectura anterior desde DBF (gastro.dbf + gasmba.dbf + anexos). IPD-5280: reemplazada por el TXT.
	*!*--------------------------------------------------------------------------------------------------------------------------
	*!*	Procedure CargarOrigen
	*!*		Use In Select("padronAux")
	*!*		Select 0
	*!*		Use (This.cDir + "gastro") Alias padronAux
	*!*
	*!*		Select * From padronAux Into Cursor padron Readwrite
	*!*
	*!*		Select padron
	*!*		Append From (This.cDir + "gasmba.DBF")
	*!*		If File(This.cDir + "gastro_act.dbf")
	*!*			Append From (This.cDir + "gastro_act.dBF")
	*!*		Endif
	*!*		If File(This.cDir + "gasmba_act.dbf")
	*!*			Append From (This.cDir + "gasmba_act.DBF")
	*!*		Endif
	*!*		Select padron
	*!*		Go Top
	*!*
	*!*		Return .T.
	*!*	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Repetidos dentro del archivo (sobre las filas validas):
	*!*   - Documento repetido: se procesa solo la ultima linea con ese documento (el documento es unico).
	*!*   - Clave CUIL+parentesco repetida: se procesan todas (queda la ultima) y se informa.
	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure DepurarRepetidos
		Use In Select("mwkDocRep948")
		Use In Select("mwkDocDes948")
		Use In Select("mwkDup948")
		Use In Select("mwkDupL948")

		* Documento efectivo: el titular sin documento lo toma del CUIL (igual que MapearPersonaEstandar).
		Select Iif(Val(DOCUMENTO) = 0, Val(Substr(CUIL, 3, 8)), Val(DOCUMENTO)) As DOCEF, Max(LINEA) As ULTIMA ;
			From padron Group By 1 Having Count(*) > 1 Into Cursor mwkDocRep948

		If Reccount("mwkDocRep948") > 0
			Select p.LINEA, d.ULTIMA From padron p ;
				Join mwkDocRep948 d On Iif(Val(p.DOCUMENTO) = 0, Val(Substr(p.CUIL, 3, 8)), Val(p.DOCUMENTO)) = d.DOCEF ;
				Where p.LINEA < d.ULTIMA Order By 1 Into Cursor mwkDocDes948

			This.nDocRepetidos = Reccount("mwkDocDes948")
			Select mwkDocDes948
			Scan
				This.cLogRepetidos = This.cLogRepetidos + "Linea " + Transform(mwkDocDes948.LINEA) + ;
					": documento repetido en el archivo; se procesa solo la linea " + Transform(mwkDocDes948.ULTIMA) + Chr(13) + Chr(10)
			Endscan

			Select * From padron Where LINEA Not In (Select LINEA From mwkDocDes948) Into Cursor padronTmp948 Readwrite
			Use In Select("padron")
			Select * From padronTmp948 Into Cursor padron Readwrite
			Use In Select("padronTmp948")
		Endif

		Select CUIL, PARENTESCO From padron Group By CUIL, PARENTESCO Having Count(*) > 1 Into Cursor mwkDup948
		This.nClavesRepetidas = Reccount("mwkDup948")
		If This.nClavesRepetidas > 0
			Select p.LINEA From padron p Join mwkDup948 d On p.CUIL == d.CUIL And p.PARENTESCO == d.PARENTESCO ;
				Order By 1 Into Cursor mwkDupL948
			Select mwkDupL948
			Scan
				This.cLogRepetidos = This.cLogRepetidos + "Linea " + Transform(mwkDupL948.LINEA) + ;
					": clave CUIL+parentesco repetida en el archivo; se procesan todas y queda la ultima" + Chr(13) + Chr(10)
			Endscan
		Endif

		Use In Select("mwkDocRep948")
		Use In Select("mwkDocDes948")
		Use In Select("mwkDup948")
		Use In Select("mwkDupL948")
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure CuilValido(tcCuil)
		Return Substr(tcCuil, 3, 1) == "-" And Substr(tcCuil, 12, 1) == "-" And This.SoloDigitos(Chrtran(tcCuil, "-", "")) ;
			And Len(Chrtran(tcCuil, "-", "")) = 11
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure SoloDigitos(tcTexto)
		Return !Empty(tcTexto) And Len(Chrtran(tcTexto, "0123456789", "")) = 0
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure AgregarError(tnLinea, tcMotivo)
		&& Solo numero de linea y motivo: el log no lleva datos de afiliados.
		This.cLogErrores = This.cLogErrores + Iif(tnLinea > 0, "Linea " + Transform(tnLinea) + ": ", "") + tcMotivo + Chr(13) + Chr(10)
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure GrabarLog(tcFile)
		&& Log de la validacion: c:\temp\errores_padron948_<fecha-hora>.txt. Sin datos de afiliados.
		This.cArchivoLog = "c:\temp\errores_padron948_" + Ttoc(Datetime(), 1) + ".txt"
		Strtofile("Padron 948 (GASTRO) - " + Iif(This.lPreview, "previsualizacion", "ejecucion") + " - " + Ttoc(Datetime()) + Chr(13) + Chr(10) + ;
			"Archivo: " + tcFile + Chr(13) + Chr(10) + ;
			"Lineas de afiliados leidas: " + Transform(This.nLineasLeidas) + Chr(13) + Chr(10) + ;
			"Registros salteados por error: " + Transform(This.nSalteados) + ;
			" (no se pasivan: " + Transform(This.nProtegidos) + " / se pasivan si estaban vigentes: " + ;
			Transform(This.nSalteados - This.nProtegidos) + ")" + Chr(13) + Chr(10) + ;
			"Lineas descartadas por documento repetido en el archivo: " + Transform(This.nDocRepetidos) + Chr(13) + Chr(10) + ;
			"Claves CUIL+parentesco repetidas en el archivo: " + Transform(This.nClavesRepetidas) + Chr(13) + Chr(10) + ;
			"Afiliados a procesar: " + Iif(Used("padron"), Transform(Reccount("padron")), "0") + Chr(13) + Chr(10) + ;
			Chr(13) + Chr(10) + "--- Registros con error" + Chr(13) + Chr(10) + ;
			Iif(Empty(This.cLogErrores), "(ninguno)" + Chr(13) + Chr(10), This.cLogErrores) + ;
			Chr(13) + Chr(10) + "--- Repetidos en el archivo" + Chr(13) + Chr(10) + ;
			Iif(Empty(This.cLogRepetidos), "(ninguno)" + Chr(13) + Chr(10), This.cLogRepetidos), This.cArchivoLog)
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure InformarErrores(tcFile)
		&& Error grave en la validacion: no se procesa nada.
		Local lcMuestra

		This.GrabarLog(tcFile)

		lcMuestra = Left(This.cLogErrores, 800)
		Messagebox("ERROR GRAVE: el padron NO se proceso." + Chr(13) + ;
			"No se modifico ni se pasivo ningun afiliado." + Chr(13) + Chr(13) + lcMuestra + Chr(13) + ;
			"Detalle completo en:" + Chr(13) + This.cArchivoLog, 16, "Padron 948")
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MostrarResumenPrevio
		Local lnRet, lnEntidad, ldFechaTope, lnGastro, lnGasmba, lcVigentes

		lnEntidad = This.nEntidad
		ldFechaTope = This.dFechaTope

		Select padron
		Count For Alltrim(OBRASOC) == "GASTRO" To lnGastro
		Count For Alltrim(OBRASOC) == "GASMBA" To lnGasmba

		lnRet = SQLExec(mcon1, "select count(*) as cant from PadCabe where entidad = ?lnEntidad and fecegreso = ?ldFechaTope", "mwkVig948")
		lcVigentes = Iif(lnRet > 0, Transform(mwkVig948.cant), "(no se pudo consultar)")
		Use In Select("mwkVig948")

		Select padron
		Go Top

		Messagebox("Padron GASTRO validado." + Chr(13) + Chr(13) + ;
			"Afiliados a procesar: " + Transform(Reccount("padron")) + ;
			"  (GASTRO " + Transform(lnGastro) + " / GASMBA " + Transform(lnGasmba) + ")" + Chr(13) + ;
			"Registros salteados por error: " + Transform(This.nSalteados) + ;
			"  (no se pasivan: " + Transform(This.nProtegidos) + ")" + Chr(13) + ;
			"Lineas descartadas por documento repetido: " + Transform(This.nDocRepetidos) + Chr(13) + ;
			"Claves CUIL+parentesco repetidas: " + Transform(This.nClavesRepetidas) + Chr(13) + ;
			"Vigentes hoy en la base: " + lcVigentes + Chr(13) + Chr(13) + ;
			"Antes de procesar se pasivan los documentos duplicados en la base (queda el Id mas alto)." + Chr(13) + ;
			"Al finalizar se pasivaran los vigentes que no vengan en el archivo." + Chr(13) + ;
			"Fecha del servidor: " + Dtoc(This.dHoy) + Chr(13) + Chr(13) + ;
			"Detalle en:" + Chr(13) + This.cArchivoLog, Iif(This.nSalteados > 0, 48, 64), "Padron 948")
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Antes de procesar: el documento debe ser unico entre los vigentes de la entidad. Si se repite, queda
	*!* el registro de Id mas alto y se pasivan los demas. (No hay baja masiva previa: ver AplicarBajasFinales.)
	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure AplicarBajas
		Local lnRet, lnEntidad, ldFechaTope

		lnEntidad = This.nEntidad
		ldFechaTope = This.dFechaTope
		This.nBajasDuplicados = 0

		Wait "BUSCANDO DOCUMENTOS DUPLICADOS, AGUARDE ..." Window Nowait

		Use In Select("mwkVigDoc948")
		Use In Select("mwkDupDoc948")
		Use In Select("mwkBajaDup948")

		lnRet = SQLExec(mcon1, "select Id, Documento from PadCabe where entidad = ?lnEntidad and fecegreso = ?ldFechaTope " + ;
			"and Documento > 0", "mwkVigDoc948")
		If lnRet < 0
			This.Abortar("no se pudo leer PadCabe para controlar documentos duplicados")
			Wait Clear
			Return
		Endif

		Select Documento, Max(Id) As IdMax From mwkVigDoc948 Group By Documento Having Count(*) > 1 Into Cursor mwkDupDoc948
		Select v.Id, v.Documento From mwkVigDoc948 v Join mwkDupDoc948 d On v.Documento = d.Documento ;
			Where v.Id < d.IdMax Into Cursor mwkBajaDup948

		Select mwkBajaDup948
		Scan All
			Wait "Pasivando duplicado " + Transform(mwkBajaDup948.Id) + ". Aguarde" Window Nowait
			If !This.PasivarPadCabe(mwkBajaDup948.Id, 5, mwkBajaDup948.Documento)
				This.Abortar("fallo al pasivar un documento duplicado en PadCabe (Id " + Transform(mwkBajaDup948.Id) + ")")
				Exit
			Endif
			This.nBajasDuplicados = This.nBajasDuplicados + 1
			Select mwkBajaDup948
		Endscan

		Use In Select("mwkVigDoc948")
		Use In Select("mwkDupDoc948")
		Use In Select("mwkBajaDup948")
		Wait Clear
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure FechaIngresoAlta
		Return This.dHoy
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure FechaIngresoExistente
		Return This.dHoy
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Errores graves durante el proceso: cualquier error (SQL via FalloSql o de VFP) corta el lote.
	*!* Lo grabado hasta ese momento queda grabado (no hay transaccion), pero no se pasiva a nadie.
	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure ProcesarAfiliado
		Local loEx

		If This.lAbortado
			Return
		Endif

		Try
			DoDefault()
		Catch To loEx
			If !This.lAbortado
				This.Abortar("error " + Transform(loEx.ErrorNo) + " (" + loEx.Message + ") en " + loEx.Procedure + ;
					" linea " + Transform(loEx.LineNo) + ", linea " + Transform(padron.LINEA) + " del archivo")
			Endif
		Endtry
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure FalloSql(tcMensaje)
		Local lcDetalle
		Local Array laErr[1]

		lcDetalle = Iif(Aerror(laErr) > 0, " / " + Transform(laErr[3]), "")
		This.Abortar(tcMensaje + lcDetalle + Iif(Used("padron"), ", linea " + Transform(padron.LINEA) + " del archivo", ""))
		Throw "PADRON948_ABORTADO"
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure Abortar(tcMotivo)
		&& Marca el lote como fallido: el bucle de Ejecutar se detiene y no se aplican las bajas finales.
		If !This.lAbortado
			This.lAbortado = .T.
			This.cMotivoAborto = tcMotivo
		Endif
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure PasivarPadCabe(tnId, tnTarea, tvDocumento)
		&& fecegreso = fecha del servidor y cierre de la vigencia abierta. Devuelve .F. si falla.
		Local lnRet, lnId, ldHoy, ldFechaTope

		lnId = tnId
		ldHoy = This.dHoy
		ldFechaTope = This.dFechaTope

		lnRet = SQLExec(mcon1, "Update PadCabe set fecegreso = ?ldHoy where ID = ?lnId")
		If lnRet < 0
			Return .F.
		Endif

		lnRet = SQLExec(mcon1, "Update PadVigencia set fechahasta = ?ldHoy where IdPadCabe = ?lnId and fechahasta = ?ldFechaTope")
		If lnRet < 0
			Return .F.
		Endif

		This.GraboControl(lnId, ldHoy, tnTarea, Nvl(tvDocumento, 0))
		Return .T.
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure AplicarBajasFinales
		&& Pasiva los vigentes de la entidad que no se procesaron hoy (fecingreso <> fecha del servidor), salvo los
		&& documentos de registros salteados con documento valido (mwkProt948), que quedan como estan.
		Local lnRet, lnEntidad, ldHoy, ldFechaTope

		lnEntidad = This.nEntidad
		ldHoy = This.dHoy
		ldFechaTope = This.dFechaTope
		This.nBajas = 0
		This.nNoPasivados = 0

		Wait "BUSCANDO AFILIADOS A PASIVAR, AGUARDE ..." Window Nowait

		Use In Select("mwkBaja948")
		Use In Select("mwkBajaF948")

		lnRet = SQLExec(mcon1, "select Id, Documento from PadCabe where entidad = ?lnEntidad and fecegreso = ?ldFechaTope " + ;
			"and (fecingreso <> ?ldHoy or fecingreso is null)", "mwkBaja948")
		If lnRet < 0
			This.Abortar("no se pudo leer los afiliados a pasivar")
			Wait Clear
			Return
		Endif

		If Used("mwkProt948") And Reccount("mwkProt948") > 0
			Select Id, Documento From mwkBaja948 Where Nvl(Documento, 0) Not In (Select DOCUMENTO From mwkProt948) ;
				Into Cursor mwkBajaF948
		Else
			Select Id, Documento From mwkBaja948 Into Cursor mwkBajaF948
		Endif
		This.nNoPasivados = Reccount("mwkBaja948") - Reccount("mwkBajaF948")

		Select mwkBajaF948
		Scan All
			Wait "Pasivando registro " + Transform(mwkBajaF948.Id) + ". Aguarde" Window Nowait
			If !This.PasivarPadCabe(mwkBajaF948.Id, 4, mwkBajaF948.Documento)
				This.Abortar("fallo al pasivar ausentes (Id " + Transform(mwkBajaF948.Id) + "); quedaron " + ;
					Transform(Reccount("mwkBajaF948") - This.nBajas) + " sin pasivar")
				Exit
			Endif
			This.nBajas = This.nBajas + 1
			Select mwkBajaF948
		Endscan

		Use In Select("mwkBaja948")
		Use In Select("mwkBajaF948")
		Wait Clear
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	*!* Informe final: pantalla y al final del log de la ejecucion.
	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MostrarFin(tcCsv)
		Local lcTexto

		lcTexto = This.TextoFin(tcCsv)

		If !Empty(This.cArchivoLog)
			Strtofile(Chr(13) + Chr(10) + "--- Resultado de la ejecucion (" + Ttoc(Datetime()) + ")" + Chr(13) + Chr(10) + lcTexto + Chr(13) + Chr(10), ;
				This.cArchivoLog, 1)
		Endif

		Use In Select("mwkProt948")

		Messagebox(lcTexto, Iif(This.lAbortado, 16, 64), "Padron 948")
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure TextoFin(tcCsv)
		Local lnAltas, lnCambios, lnSinCambios, lcTexto

		Select dbcontrol
		Count For Tarea = 1 To lnAltas
		Count For Tarea = 2 To lnCambios
		Count For Tarea = 3 To lnSinCambios

		lcTexto = Iif(This.lAbortado, "PROCESO INCOMPLETO - ERROR GRAVE", "FIN DEL PROCESO") + Chr(13) + Chr(10) + Chr(13) + Chr(10) + ;
			"Altas: " + Transform(lnAltas) + Chr(13) + Chr(10) + ;
			"Con cambios: " + Transform(lnCambios) + Chr(13) + Chr(10) + ;
			"Sin cambios: " + Transform(lnSinCambios) + Chr(13) + Chr(10) + ;
			"Pasivados por documento duplicado en la base: " + Transform(This.nBajasDuplicados) + Chr(13) + Chr(10) + ;
			"Pasivados por no venir en el archivo: " + Transform(This.nBajas) + Chr(13) + Chr(10) + ;
			"Vigentes no pasivados (registro salteado con su documento): " + Transform(This.nNoPasivados) + Chr(13) + Chr(10) + ;
			"Registros salteados por error: " + Transform(This.nSalteados) + Chr(13) + Chr(10) + ;
			"Lineas descartadas por documento repetido en el archivo: " + Transform(This.nDocRepetidos) + Chr(13) + Chr(10) + ;
			"Claves CUIL+parentesco repetidas en el archivo: " + Transform(This.nClavesRepetidas) + Chr(13) + Chr(10)

		If This.lAbortado
			lcTexto = lcTexto + Chr(13) + Chr(10) + "Motivo: " + This.cMotivoAborto + Chr(13) + Chr(10) + ;
				"NO se pasivo a ningun afiliado ausente. Lo grabado hasta el error quedo grabado." + Chr(13) + Chr(10) + ;
				"Corrija el problema y vuelva a ejecutar el padron completo." + Chr(13) + Chr(10)
		Endif

		lcTexto = lcTexto + Chr(13) + Chr(10) + "Archivo de control: " + tcCsv + Chr(13) + Chr(10) + "Detalle: " + This.cArchivoLog

		Return lcTexto
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MapearAfiliado
		This.nNroAso = Val(padron.cuil+padron.parentesco)
		This.nGrupoFamiliar = Val(padron.cuil)

		* Marcelo Torres, 26/12/2022
		If Upper(Alltrim(padron.Obrasoc)) = "GASTRO"
			This.nPlan = 151
		Endif
		If Upper(Alltrim(padron.Obrasoc)) = "GASMBA"
			This.nPlan = 152
		Endif

		This.cTipoBeneficiario = Alltrim(padron.tipo_afi)  && 11/11/2023 - Marcelo Torres
		This.cAf = padron.AF                               && 13/04/2026

		* IPD-5280: TIPODOC ya trae el codigo del sistema (ver CargarOrigen); no se intercambian 3 y 4.
		*!*	This.MapearPersonaEstandar(This.TipoDocIntercambiado(), Alltrim(Iif(padron.sexo,'M','F')))
		This.MapearPersonaEstandar(Val(padron.tipodoc), Alltrim(Iif(padron.sexo,'M','F')))
	Endproc

Enddefine


*!*==============================================================================================================================
*!* 80 - OSPSIP. Origen: el DBF elegido por el usuario.
*!*==============================================================================================================================
Define Class padron_80 As padron_importador

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure CargarOrigen
		Local lcFile

		lcFile = Left(This.cDir,Len(This.cDir)-1)

		Use In Select("padronAux")
		Select 0
		Use (lcFile) Alias padronAux

		Select * From padronAux Into Cursor padron Readwrite

		Select padron
		Go Top

		Return .T.
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure AplicarBajas
		This.AplicarBajasPorAusencia()
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MapearAfiliado
		*!* 20230113 gus
		This.nNroAso = Val(Alltrim(padron.cuil)+padron.parentesco)
		This.nGrupoFamiliar = Val(padron.cuil)

		This.MapearPersonaEstandar(This.TipoDocIntercambiado(), Alltrim(Iif(padron.sexo,'M','F')))
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure NroAfiliadoAlternativoAlta
		Local lcAfiAlt

		lcAfiAlt = Transform(This.nNroAso)

		Return Left(lcAfiAlt,11)+"/"+Right(lcAfiAlt,2)
	Endproc

Enddefine


*!*==============================================================================================================================
*!* 982 - OSPCRA. Origen: ospcra.dbf
*!*==============================================================================================================================
Define Class padron_982 As padron_importador

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure CargarOrigen
		Use In Select("padron")
		Select 0
		Use (This.cDir + "ospcra") Alias padron

		Return .T.
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MapearAfiliado
		Local lcParentesco, ldFecNac

		lcParentesco = padron.afil_orden
		This.nNroAso = Val(Alltrim(Str(padron.afil_numer,20,0))+lcParentesco)
		This.nGrupoFamiliar = Val(Alltrim(Str(padron.afil_numer,20,0)))

		This.cApellidoSolo = This.LimpiarTexto(padron.apellido)
		This.cNombreSolo = This.LimpiarTexto(padron.nombre)
		This.cApellido = This.cApellidoSolo + " " + This.cNombreSolo
		This.cPmi = ""
		This.cAntecedente = ""

		This.nTipoDocumento = 5
		Do Case
		Case Alltrim(padron.tdoc) = 'D.N.I'
			This.nTipoDocumento = 4
		Case Alltrim(padron.tdoc) = 'Cédula de Identid'
			This.nTipoDocumento = 3
		Case Alltrim(padron.tdoc) = 'Libreta Cívica'
			This.nTipoDocumento = 2
		Case Alltrim(padron.tdoc) = 'Libreta de Enrola'
			This.nTipoDocumento = 1
		Endcase

		This.nDocumento = padron.Doc
		This.nCuil = 0
		ldFecNac = Ctod(padron.fecnac)
		This.dFecNac = This.NormalizarFecNac(ldFecNac)
		This.cSexo = Alltrim(padron.sexo)
	Endproc

Enddefine


*!*==============================================================================================================================
*!* 42 - DOSUBA. Origen: todos los *.xlsx de la carpeta, hoja "Hoja1". (Marcelo Torres, 25/06/2024)
*!*==============================================================================================================================
Define Class padron_42 As padron_importador

	lRecargaEnEjecucion = .F.
	lGrabaOtrosDatosEnAlta = .F.

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure CargarOrigen
		This.CreaEstrucDosuba()
		This.LlenaDosuba(This.cDir)

		Return This.PasarDosubaAPadron("DOSUBA")
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MapearAfiliado
		This.ClaveDefecto()
		This.MapearPersonaEstandar(This.TipoDocDosuba(Val(padron.tipodoc)), Alltrim(padron.sexo))
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure TipoDocDosuba(tnTipoDosuba)
		Local lnTipoSG

		Select mwkDocuDosuba
		Go Top
		Scan All
			If mwkDocuDosuba.TipoDosuba = tnTipoDosuba
				lnTipoSG = mwkDocuDosuba.TipoSG
				Exit
			Endif
		Endscan

		Return lnTipoSG
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure LlenaDosuba(tcRuta)
		Local laArchivos, lnArchivos, lcExcel, loSheet, lnIn, lnX, lnRegistros, lcFecNacim, lcAfiliado, lcCurrent

		lcCurrent = Sys(2003)

		Set Default To (tcRuta)

		Dimension laArchivos(1)
		lnArchivos = Adir(laArchivos,"*.xlsx")

		For lnX = 1 To lnArchivos

			lcExcel = Alltrim(laArchivos(lnX,1))
			loSheet = This.AbrirHojaExcel(tcRuta+lcExcel, "Hoja1")
			lnRegistros = loSheet.UsedRange.Rows.Count

			For lnIn = 2 To lnRegistros

				Wait "Leyendo registro " + Transform(lnIn)+" del EXCEL, Aguarde ... " Window Nowait

				lcFecNacim = Alltrim(Transform(Round(loSheet.cells(lnIn,09).Value,0)))
				lcFecNacim = Right(lcFecNacim,2)+"-"+Substr(lcFecNacim,5,2)+"-"+Left(lcFecNacim,4)
				lcAfiliado = Alltrim(Transform(Nvl(loSheet.cells(lnIn,05).Value,0)))
				lcAfiliado = Left(lcAfiliado,Len(lcAfiliado)-2)

				Select mwkDosuba
				Append Blank

				Replace apellido With Alltrim(loSheet.cells(lnIn,06).Value)+" "+ Alltrim(loSheet.cells(lnIn,07).Value), ;
					documento With Alltrim(Transform(Nvl(loSheet.cells(lnIn,11).Value,0))), ;
					tipodoc With Alltrim(Transform(Nvl(loSheet.cells(lnIn,10).Value,0))), ;
					nroafil With lcAfiliado, ;
					parentesco With Right(Alltrim(Transform(Nvl(loSheet.cells(lnIn,05).Value,0))),2)

				If Vartype(Nvl(loSheet.cells(lnIn,15).Value,"")) = "C"
					Replace localidad With Alltrim(Nvl(loSheet.cells(lnIn,15).Value,""))
				Else
					Replace localidad With 'CIUDAD AUTONOMA DE BUENOS AIRES'
				Endif

				Replace cp With Transform(Nvl(loSheet.cells(lnIn,14).Value,0)), ;
					c_fecnac With Ctod(lcFecNacim), ;
					sexo With Alltrim(Nvl(loSheet.cells(lnIn,08).Value,""))

			Next

			This.CerrarExcel()
			loSheet = .Null.

		Next

		Set Default To (lcCurrent)
	Endproc

Enddefine


*!*==============================================================================================================================
*!* 444 OSTEL activos, 650 OSTEL jubilados, 712 OSPETELCO, 93 Fideicomiso telefónicos.
*!* Origen: todos los *.xlsx de la carpeta, hoja "Hoja1", filtrando por la obra social de la columna 1.
*!* Usa la misma estructura de cursor que DOSUBA.
*!*==============================================================================================================================
Define Class padron_telefonicos As padron_importador

	lRecargaEnEjecucion = .F.

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure CargarOrigen
		This.CreaEstrucDosuba()
		This.LlenaTelefonicos(This.cDir)

		Return This.PasarDosubaAPadron("TELEFONICOS")
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MapearAfiliado
		Local lnTipoDocumento

		This.ClaveDefecto()

		If This.nEntidad = 444
			lnTipoDocumento = This.TipoDocIntercambiado()
		Else
			lnTipoDocumento = 0
			If Val(padron.tipodoc) > 5
				lnTipoDocumento = 5
			Endif
		Endif

		This.MapearPersonaEstandar(lnTipoDocumento, "")
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure ObraSocial
		Local lcObraSoc

		lcObraSoc = ""
		Do Case
		Case This.nEntidad = 712
			lcObraSoc = "OSPETELCO"
		Case This.nEntidad = 650
			lcObraSoc = "OSTEL JUBILADOS"
		Case This.nEntidad = 93
			lcObraSoc = "FIDEICOMISO"
		Case This.nEntidad = 444
			lcObraSoc = "OSTEL"
		Endcase

		Return lcObraSoc
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure LlenaTelefonicos(tcRuta)
		Local laArchivos, lnArchivos, lcExcel, loSheet, lnIn, lnX, lnRegistros, lcCurrent, ;
			lcObraSoc, lcObraSocTemp, lcAfiliado, lcPariente

		lcCurrent = Sys(2003)
		lcObraSoc = This.ObraSocial()

		Set Default To (tcRuta)

		Dimension laArchivos(1)
		lnArchivos = Adir(laArchivos,"*.xlsx")

		For lnX = 1 To lnArchivos

			lcExcel = Alltrim(laArchivos(lnX,1))
			loSheet = This.AbrirHojaExcel(tcRuta+lcExcel, "Hoja1")
			lnRegistros = loSheet.UsedRange.Rows.Count

			For lnIn = 2 To lnRegistros

				Wait "Leyendo registro " + Transform(lnIn)+" del EXCEL, Aguarde ... " Window Nowait

				* la columna 1 tiene los datos de la entidad
				If Empty(Alltrim(Nvl(loSheet.cells(lnIn,01).Value,"")))
					Exit
				Endif

				lcObraSocTemp = Upper(Alltrim(Nvl(loSheet.cells(lnIn,01).Value,"")))

				If At(lcObraSoc,lcObraSocTemp) > 0

					Select mwkDosuba
					Append Blank

					If This.nEntidad = 444
						This.SepararAfiliadoBarra(Alltrim(Nvl(loSheet.cells(lnIn,5).Value,0)), @lcAfiliado, @lcPariente)

						Replace cuil With Alltrim(Transform(loSheet.cells(lnIn,06).Value)), ;
							apellido With Alltrim(loSheet.cells(lnIn,02).Value), ;
							documento With Alltrim(Transform(Nvl(loSheet.cells(lnIn,3).Value,0))), ;
							tipodoc With "4", ;
							nroafil With lcAfiliado, ;
							parentesco With lcPariente, ;
							c_fecnac With Ttod(loSheet.cells(lnIn,7).Value), ;
							sexo With Left(Alltrim(Nvl(loSheet.cells(lnIn,04).Value,"")),1), ;
							Obrasoc With Alltrim(Nvl(loSheet.cells(lnIn,01).Value,"")), ;
							codent With This.nEntidad
					Else
						Replace cuil With Alltrim(Transform(loSheet.cells(lnIn,07).Value)), ;
							apellido With Alltrim(loSheet.cells(lnIn,02).Value), ;
							documento With Alltrim(Transform(Nvl(loSheet.cells(lnIn,3).Value,0))), ;
							tipodoc With "4", ;
							nroafil With Alltrim(Transform(Nvl(loSheet.cells(lnIn,5).Value,0))), ;
							parentesco With Alltrim(Transform(Nvl(loSheet.cells(lnIn,6).Value,0))), ;
							c_fecnac With Ttod(loSheet.cells(lnIn,8).Value), ;
							sexo With Left(Alltrim(Nvl(loSheet.cells(lnIn,04).Value,"")),1), ;
							Obrasoc With Alltrim(Nvl(loSheet.cells(lnIn,01).Value,"")), ;
							codent With This.nEntidad
					Endif

				Endif

			Next

			This.CerrarExcel()
			loSheet = .Null.

		Next

		Set Default To (lcCurrent)
	Endproc

Enddefine


*!*==============================================================================================================================
*!* 462 - OSDEM, obra social de músicos. Origen: el libro Excel elegido, primera hoja, datos desde la fila 9.
*!*==============================================================================================================================
Define Class padron_462 As padron_importador

	lRecargaEnEjecucion = .F.

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure CargarOrigen
		This.CreaEstrucDosuba()
		This.LlenaOsdeM(Left(This.cDir,Len(This.cDir)-1))

		Return This.PasarDosubaAPadron("MUSICOS")
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MapearAfiliado
		This.ClaveDefecto()
		This.MapearPersonaEstandar(Val(padron.tipodoc), Alltrim(padron.sexo))
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure LlenaOsdeM(tcLibro)
		Local loSheet, lnIn, lnRegistros, lcAfiliado, lcPariente, lcCuil

		loSheet = This.AbrirHojaExcel(tcLibro, 1)
		lnRegistros = loSheet.UsedRange.Rows.Count

		For lnIn = 9 To lnRegistros

			Wait "Leyendo registro " + Transform(lnIn)+" del EXCEL, Aguarde ... " Window Nowait

			* la columna 1 tiene los datos de la entidad
			If Empty(Nvl(loSheet.cells(lnIn,01).Value,""))
				Exit
			Endif

			Select mwkDosuba
			Append Blank

			lcCuil = Strtran(Alltrim(loSheet.cells(lnIn,09).Value),"-","")
			This.SepararAfiliadoBarra(Alltrim(Transform(Nvl(loSheet.cells(lnIn,1).Value,0))), @lcAfiliado, @lcPariente)

			Replace cuil With lcCuil, ;
				apellido With Alltrim(loSheet.cells(lnIn,03).Value), ;
				documento With Alltrim(Transform(Nvl(loSheet.cells(lnIn,8).Value,0))), ;
				tipodoc With "4", ;
				nroafil With lcAfiliado, ;
				parentesco With lcPariente, ;
				c_fecnac With Ttod(loSheet.cells(lnIn,4).Value), ;
				sexo With Alltrim(Nvl(loSheet.cells(lnIn,06).Value,"")), ;
				codent With This.nEntidad

		Next

		This.CerrarExcel()
		loSheet = .Null.
	Endproc

Enddefine


*!*==============================================================================================================================
*!* 162 / 163 - CMQS Junín / Gerenciadora de Salud. Origen: el libro Excel elegido, primera hoja, desde la fila 2.
*!*==============================================================================================================================
Define Class padron_162_163 As padron_importador

	lRecargaEnEjecucion = .F.

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure CargarOrigen
		This.CreaEstrucDosuba()
		This.Llena162_163(Left(This.cDir,Len(This.cDir)-1))

		Return This.PasarDosubaAPadron("CMQS Junín/Gerenciadora de Salud")
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Procedure MapearAfiliado
		This.ClaveDefecto()
		This.MapearPersonaEstandar(Val(padron.tipodoc), Alltrim(padron.sexo))
	Endproc

	*!*--------------------------------------------------------------------------------------------------------------------------
	Protected Procedure Llena162_163(tcLibro)
		Local loSheet, lnIn, lnRegistros

		loSheet = This.AbrirHojaExcel(tcLibro, 1)
		lnRegistros = loSheet.UsedRange.Rows.Count

		For lnIn = 2 To lnRegistros

			Wait "Leyendo registro " + Transform(lnIn)+" del EXCEL, Aguarde ... " Window Nowait

			* la columna 1 tiene los datos de la entidad
			If Empty(Nvl(loSheet.cells(lnIn,01).Value,""))
				Exit
			Endif

			Select mwkDosuba
			Append Blank

			Replace apellido With Alltrim(loSheet.cells(lnIn,03).Value)+" "+ Alltrim(loSheet.cells(lnIn,04).Value), ;
				documento With Alltrim(Transform(Nvl(loSheet.cells(lnIn,9).Value,0))), ;
				tipodoc With "4", ;
				nroafil With Alltrim(Nvl(loSheet.cells(lnIn,1).Value,'')), ;
				parentesco With Alltrim(Nvl(loSheet.cells(lnIn,2).Value,'')), ;
				c_fecnac With loSheet.cells(lnIn,7).Value, ;
				sexo With Alltrim(Nvl(loSheet.cells(lnIn,06).Value,"")), ;
				codent With This.nEntidad

		Next

		This.CerrarExcel()
		loSheet = .Null.
	Endproc

Enddefine
