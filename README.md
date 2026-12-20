# DNIe para portátiles con Snapdragon X (Windows ARM64)

Prepara un portátil con procesador **Qualcomm Snapdragon X** para usar el **DNI
electrónico** español. Incluye un indicador de bandeja opcional que muestra si la
tarjeta está introducida (sin procesos residentes por defecto).

> **Estado**: probado y funcionando en un ordenador con Snapdragon X y Windows 11
> ARM64, con lector ACS CCID y DNIe vigente. Acceso verificado en sedes electrónicas.

---

## Aviso importante

**Proyecto no oficial.** No está afiliado, respaldado ni revisado por la Dirección
General de la Policía, la Fábrica Nacional de Moneda y Timbre (FNMT-RCM), el Ministerio
del Interior ni ninguna administración pública española. *DNIe* y *DNI electrónico* son
marcas de la Dirección General de la Policía; se usan aquí únicamente para identificar el
producto con el que este software es compatible.

**Úsalo bajo tu responsabilidad.** Lee las notas de seguridad de más abajo antes de nada:
un PIN introducido mal tres veces **bloquea el DNIe** y obliga a desbloquearlo
presencialmente en una comisaría.

Este proyecto no incluye ni redistribuye software de terceros: **OpenSC** y los
certificados raíz se descargan en el momento de la instalación desde sus fuentes
oficiales y se verifica su integridad (SHA256 y huella digital) antes de usarse.

---

## Por qué hace falta esto

Windows on ARM emula aplicaciones x86/x64, pero **no emula controladores**. El DNIe
necesita un *smart card minidriver* y la FNMT / la Policía Nacional sólo publican
versiones **x86 y x64**. Sin ese componente, Windows ve el lector y la tarjeta pero
muestra *"Tarjeta inteligente desconocida"*.

Lo que faltaba no es hardware ni la tarjeta: **es el middleware**. Este paquete lo
sustituye por **OpenSC**, un middleware libre que ya incluye un driver propio del
DNIe (con soporte del canal seguro CWA 14890) y que **sí compila para Windows
ARM64** desde mayo de 2025.

### No se puede "clonar" un DNIe

Las claves privadas viven dentro del chip y **no se pueden extraer** — es el
fundamento de la firma cualificada. Ninguna app puede sustituir la tarjeta copiándola:
cualquier alternativa tiene que *hablar con el chip físico*. Por eso la solución es
middleware, no un clon.

---

## Uso

Cada script tiene su lanzador `.cmd`, para que **no tengas que lidiar con la política
de ejecución de PowerShell** (que en muchos equipos viene en `Restricted` y bloquea
los `.ps1`). Basta con ejecutar o hacer doble clic:

| Para qué | Lanzador |
|---|---|
| **Necesito el DNIe hoy** | `Empezar.cmd` |
| Comprobar que todo funciona | `Verificar.cmd` |
| Algo falla | `Diagnostico.cmd` |
| Preparar este equipo | `Instalar.cmd` *(pide administrador)* |
| Ver el estado en la bandeja *(opcional)* | `Iniciar-Indicador.cmd` |
| Quitar el indicador | `Detener.cmd` *(o cierra su ventana)* |
| Dejarlo como estaba | `Desinstalar.cmd` *(pide administrador)* |

Los lanzadores son de una línea: llaman al `.ps1` correspondiente con
`-ExecutionPolicy Bypass`, **sin cambiar la política de seguridad de tu equipo**.

> **¿Prefieres ejecutar los `.ps1` directamente?** Tienes dos opciones:
> - Por sesión: `powershell -ExecutionPolicy Bypass` y ya puedes lanzarlos.
> - Permanente (solo tu usuario): `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.
>   Es un cambio de configuración de seguridad; hazlo solo si lo tienes claro.

Recomendación: **ejecuta `Instalar.cmd` con el DNIe ya introducido en el lector**.
Si no, el script lo detecta, te pide que lo pongas y sigue.

---

## Qué instala

| Componente | Para qué | Cómo se verifica |
|---|---|---|
| **OpenSC 0.27.1 ARM64** | Minidriver + PKCS#11 nativos para navegadores | SHA256 + firma digital |
| **OpenSC 0.27.1 x64** | PKCS#11 para AutoFirma (que corre emulado) | SHA256 + firma digital |
| **Entrada `DNIe (OpenSC)`** en la base Calais | Que Windows sepa qué minidriver cargar | — |
| **AC RAIZ DNIE 2** | Que la cadena de certificados cierre | Huella SHA-1 contra la oficial |
| **AutoFirma** (comprobación) | Leer los certificados del DNIe para firmar | `listaliases -store dni` |
| **opensc-notify** + `opensc.conf` | Avisos del sistema al insertar/extraer | Las notificaciones vienen **desactivadas**; se activan en `opensc.conf` |

### Uso ocasional, sin procesos residentes

Este paquete está diseñado para un uso **de unas pocas veces al mes**: por eso **no deja
nada corriendo en segundo plano**. No hay polling continuo ni procesos al arranque.

Cuando necesites el DNIe:

```text
Empezar.cmd
```

Comprueba los componentes, mira si la tarjeta está puesta, te dice si todo está listo,
te ofrece abrir una sede electrónica **y termina**.

#### El indicador de bandeja (opcional)

Si mientras haces un trámite quieres ver el estado en la bandeja:

```text
Iniciar-Indicador.cmd       (icono verde/gris segun haya DNIe o no)
Detener.cmd                 (y lo quitas; o simplemente cierra su ventana)
```

El indicador muestra **siempre** si la tarjeta está puesta (verde = conectado,
gris = sin tarjeta) y avisa al cambiar, con el ATR real en el menú contextual.

`opensc-notify.exe` (incluido en OpenSC) hace las notificaciones nativas de inserción
y extracción; también está disponible, y su configuración se activa en `opensc.conf`,
que **viene desactivada por defecto**.

> **¿Quieres el indicador siempre activo?** Ejecuta `Instalar.ps1 -ConIndicador` y
> quedará en el arranque. Ten en cuenta que hace una comprobación cada 3 segundos.

---

## Lo que este paquete ha tenido que resolver

Estos son los tres escollos que no están documentados en ningún sitio oficial y que
explican casi todos los fracasos:

### 1. El ATR guardado en el registro debe venir YA enmascarado

Windows evalúa la coincidencia así:

```
(ATR_de_la_tarjeta AND ATRMask)  ==  ATR_registrado
```

y la documentación de Microsoft exige que el ATR almacenado sea **el valor esperado
después de aplicar la máscara**:

> *"The smart card ATR value that is stored in the registry should be the expected
> value after the ATRMask has been applied to an ATR read from a smart card."*

Si guardas el ATR crudo, **Windows ignora la entrada en silencio**. El síntoma es
muy engañoso: `certutil -scinfo` falla con `0x2 ERROR_FILE_NOT_FOUND` en
`SCardGetCardTypeProviderName`, y la línea `---   Tarjeta:` aparece **vacía**.
Parece que "no encuentra el archivo", y lo que ocurre es que el registro no se usa.

Para el DNIe:

```
ATR     = 3B 7F 00 00 00 00 6A 44 4E 49 65 00 00 00 00 00 00 03 90 00   <- enmascarado
ATRMask = FF FF 00 FF FF FF FF FF FF FF FF 00 00 00 00 00 00 FF FF FF
```

La máscara ignora la cabecera de interfaz (byte 2) y los bytes de versión del SO
(11–16), conservando la firma `"jDNIe"`. Así **sirve para toda la familia DNIe** y
sigue valiendo si renuevas la tarjeta.

### 2. No se puede escribir en el registro con `(Get-Item).SetValue()`

PowerShell devuelve con `Get-Item` un manejador de **solo lectura** y `SetValue()`
lanza `UnauthorizedAccessException` **aunque seas administrador**. Hay que usar
`New-ItemProperty`.

### 3. AutoFirma necesita el OpenSC **x64**, no el ARM64

AutoFirma viene con un **JRE x64** y corre emulado por Prism. Un proceso x64 **no
puede cargar una DLL ARM64**, así que no le sirve el minidriver ARM64 que usan los
navegadores. Necesita su propio **PKCS#11 x64** para hablar con el chip por su
cuenta. Por eso se instalan **ambas** versiones de OpenSC.

---

## Seguridad

- **Ningún paso introduce tu PIN.** Todas las comprobaciones son de lectura.
  Si una aplicación lo pide, **lo tecleas tú**.
- Todo lo que se descarga se verifica por **SHA256** contra el publicado y por
  **firma digital** antes de instalarse.
- El certificado raíz se comprueba contra la **huella publicada por la Policía
  Nacional** antes de instalarse. Una raíz nunca se instala sin verificar.
- Todo es reversible con `Desinstalar.ps1`.

### Reglas de oro con el DNIe

1. Introducir la tarjeta en el lector **nunca** pide PIN.
2. El PIN sólo lo pide un programa cuando firma o autentica.
3. **Tres PIN erróneos seguidos bloquean el DNIe**, y desbloquearlo obliga a ir
   presencialmente a una comisaría.
4. **Nunca desconectes el lector USB con la DNIe puesta**, ni la saques mientras
   el LED parpadea (el chip es sensible a los cambios de tensión).

---

## Contenido

| Fichero | Qué hace | Residente |
|---|---|---|
| **`Empezar.cmd`** | **Punto de entrada.** Comprueba, informa, abre la sede y se cierra | **No** |
| `Instalar.cmd` | Prepara el equipo completo (8 pasos con informe) | No |
| `Verificar.cmd` | Informe de los 4 eslabones. **Sólo lectura** | No |
| `Diagnostico.cmd` | Mapa síntoma → causa → solución. **Sólo lectura** | No |
| `Desinstalar.cmd` | Revierte todo, con confirmación explícita | No |
| `Iniciar-Indicador.cmd` | Activa el icono de bandeja con el estado | Sí, hasta que lo pares |
| `Estado-DNIe.ps1` | Icono verde/gris + avisos (lo lanza el .cmd) | Sí, hasta que lo pares |
| `Detener.cmd` | Cierra el indicador (o simplemente cierra su ventana) | No |
| `*.ps1` (del mismo nombre) | El script real que ejecuta cada lanzador | — |
| `DNIe-Comun.ps1` | Funciones compartidas (no ejecutar directamente) | — |

> Los `.cmd` son lanzadores de una línea que llaman al `.ps1` con
> `-ExecutionPolicy Bypass`. Sirven para que funcionen en equipos con la
> política de ejecución en `Restricted`, **sin tocar la configuración de seguridad**.

### Parámetros de `Instalar.ps1`

| Parámetro | Efecto |
|---|---|
| `-SinAutoFirma` | No comprueba AutoFirma al terminar la instalación |
| `-SinNotify` | No prepara el indicador de bandeja |
| `-ConIndicador` | **Añade el indicador al arranque** (por defecto NO) |
| `-SoloVerificar` | No instala nada, sólo ejecuta la verificación |

### Parámetros de `Desinstalar.ps1`

| Parámetro | Efecto |
|---|---|
| `-Todo` | No pregunta, hace todo |
| `-ConservarOpenSC` | No desinstala OpenSC |
| `-ConservarRaiz` | No quita el certificado raíz |

---

## Antivirus y falsos positivos

Es probable que un antivirus (Bitdefender, Windows Defender, etc.) marque alguno de estos
ficheros como amenaza. **Es un falso positivo**, pero conviene entenderlo en vez de
esconderlo.

### Por qué se dispara

Los antivirus buscan *formas de código* características de malware, no intenciones. Esta
herramienta, en su primera versión, tenía tres de esas formas juntas:

| Forma de código | Qué le recuerda al antivirus |
|---|---|
| Un `.vbs` que lanza PowerShell **oculto** | Un *dropper* (descargador de carga) |
| `Stop-Process -Force` | Terminar procesos (posible sabotaje) |
| `.cmd` con `-ExecutionPolicy Bypass` | Evitar la política de seguridad de Windows |

Eran usos legítimos, pero con el aspecto de lo que un malware haría. **Se ha reescrito para
quitar esas formas**: no hay VBS, la ventana del indicador es **minimizada y visible** (no
oculta) y es ella misma el interruptor — la cierras y el programa termina.

### Qué hacer si tu antivirus lo marca

1. **Analiza el fichero** si quieres: el código está a la vista, sin ofuscar.
2. **Restáuralo de la cuarentena** y añade esta carpeta a las excepciones del antivirus.
   Es una carpeta de scripts propios; es el uso normal de una exclusión.
3. Si prefieres no excluir nada, puedes ejecutar los `.ps1` tal cual desde una consola:
   son los mismos ficheros, sin los lanzadores `.cmd`.

> **No recomendamos** desactivar el antivirus. Una exclusión de carpeta es la solución
> adecuada y acotada.

### Verificación de integridad

El fichero `SHA256SUMS.txt` contiene la huella de todos los componentes. Para comprobar
que nada ha sido modificado:

```powershell
Get-FileHash .\*.ps1, .\*.cmd -Algorithm SHA256
```

y compártalo con las huellas publicadas ahí.

---

## Alternativas si no quieres tocar nada de esto

- **Cl@ve / Cl@ve Firma**: firma en la nube, no necesita software ni controladores.
- **Certificado digital software FNMT** (`.p12`): sin tarjeta, sirve para autenticarte.
- **Otro equipo x64** para lo que exija el chip del DNIe.

---

## Licencia

Este proyecto se publica bajo licencia **MIT** (ver [`LICENSE`](LICENSE)): puedes usarlo,
modificarlo y redistribuirlo libremente, manteniendo el aviso de copyright.

**Qué incluye la licencia:** únicamente los scripts y la documentación de este
repositorio.

**Qué NO incluye:** el software y los certificados de terceros que los scripts descargan
en tiempo de instalación (OpenSC, certificados raíz del DNIe). Ese material tiene sus
propias licencias y sus propios titulares; **no se redistribuye aquí**, sólo se enlaza y
se descarga de sus fuentes oficiales.

---

## Créditos y referencias

- **OpenSC** — middleware libre de tarjetas inteligentes, con driver del DNIe
  procedente del proyecto *OpenDNIe* (Juan Antonio Martínez):
  <https://github.com/OpenSC/OpenSC>
- Soporte ARM64 en Windows (issue cerrada en mayo de 2025):
  <https://github.com/OpenSC/OpenSC/issues/2450>
- Documentación de Microsoft sobre *Smart Card Plug and Play* (regla del ATR):
  <https://docs.microsoft.com/en-us/windows-hardware/drivers/smartcard/smart-card-plug-and-play>
- Autoridad de Certificación Raíz del DNIe (Policía Nacional):
  <https://www.dnielectronico.es/PortalDNIe/PRF1_Cons02.action?pag=REF_077>
- AutoFirma (software libre, CTT / Administración electrónica):
  <https://github.com/ctt-gob-es/clienteafirma>
