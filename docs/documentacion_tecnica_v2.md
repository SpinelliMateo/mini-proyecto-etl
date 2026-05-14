# Documentación Técnica — Mini Proyecto ETL: SQL Server → IICS → Salesforce

## Resumen Ejecutivo

Se configuró la infraestructura completa para un pipeline ETL (Extract, Transform, Load) que extrae datos de ventas de vehículos desde una base de datos SQL Server local, los transforma mediante Informatica Intelligent Cloud Services (IICS), y los carga como Oportunidades en Salesforce. Los tres componentes están instalados, conectados y validados, listos para la creación del Mapping con las transformaciones de negocio.

---

## 1. Arquitectura General del Flujo

El flujo ETL sigue un patrón clásico de tres capas:

**Fuente (Extract):** SQL Server Express 2022 corriendo localmente, simulando la base de datos de un distribuidor ("Autos del Sur") que registra ventas de vehículos. En la arquitectura de producción, cada uno de los 94 distribuidores tendría su propia base de datos alimentada por exportaciones de SAP.

**Transformación (Transform):** Informatica IICS actúa como orquestador. No almacena datos — los toma de la fuente, les aplica lógica de negocio (limpieza, concatenación, reemplazo de caracteres, lookups relacionales), y los envía al destino. El Secure Agent instalado localmente es quien ejecuta estas operaciones, asegurando que los datos sensibles nunca transiten por la nube de Informatica.

**Destino (Load):** Salesforce Developer Edition, donde los datos transformados se insertan como registros del objeto estándar Opportunity, vinculados a cuentas (Account) existentes mediante un Lookup relacional.

Este patrón es escalable: en producción, cada distribuidor tiene su propio Secure Agent y su propia base SQL, pero todos cargan al mismo Salesforce centralizado.

---

## 2. Componente 1: SQL Server Express 2022 (Fuente de Datos)

### 2.1 ¿Qué es y por qué SQL Server?

SQL Server Express es la edición gratuita del motor de base de datos relacional de Microsoft. Lo elegimos porque la arquitectura de producción usa SQL Server como staging area para los datos exportados de SAP. Usar el mismo motor desde el mini-proyecto garantiza compatibilidad total en tipos de datos, sintaxis SQL y drivers de conexión.

SQL Server actúa como "staging area" — un punto intermedio donde los datos crudos de SAP se organizan en tablas relacionales antes de que Informatica los consuma. No es el origen real de los datos (ese es SAP), sino una capa de preparación que facilita la extracción estructurada.

### 2.2 Instalación realizada

Se instaló SQL Server 2022 Express Edition (versión 16.0.1000.6 RTM) en modo "Básico" con configuración por defecto. La instancia se registró como `SQLEXPRESS`, accesible en `localhost\SQLEXPRESS`. Adicionalmente se instaló SQL Server Management Studio (SSMS) versión 22.5.2 como interfaz gráfica de administración.

**Datos de la instancia:**
- Nombre de instancia: SQLEXPRESS
- Cadena de conexión: Server=localhost\SQLEXPRESS;Database=master;Trusted_Connection=True
- Administrador: SOLOTRANE\mateo

### 2.3 Base de datos: Daimler_Retail_DB

Se creó la base de datos `Daimler_Retail_DB` con una tabla `ventas_vehiculos` que contiene 6 campos alineados con los requerimientos del mini-proyecto:

| Campo | Tipo | Propósito |
|-------|------|-----------|
| id_venta | VARCHAR(50) | Identificador único de la venta (PK) |
| vin_vehiculo | VARCHAR(50) | Número de serie del vehículo |
| empresa_cliente | VARCHAR(100) | Nombre de la empresa compradora |
| fecha_venta | DATE | Fecha de la transacción |
| monto_total | DECIMAL(10,2) | Monto facturado |
| notas_sistema | VARCHAR(255) | Notas automáticas del sistema del distribuidor |

**Datos de prueba (5 registros):** Se insertaron registros con "trampas" intencionales que simulan errores de captura del distribuidor:
- Registros VTA-001 y VTA-003 tienen **espacios al inicio y final** del campo `vin_vehiculo` (ejemplo: ' VIN123456789 '). Estos se limpiarán con la función TRIM en IICS.
- Todos los registros tienen **guiones bajos en lugar de espacios** en el campo `notas_sistema` (ejemplo: 'Venta_Aprobada_Por_Gerencia'). Estos se limpiarán con la función REPLACE/REPLACECHR en IICS.

Los nombres en `empresa_cliente` coinciden exactamente con las Accounts creadas en Salesforce para que el Lookup funcione correctamente.

### 2.4 Configuración de seguridad para IICS

**Autenticación mixta:** Por defecto, SQL Server Express se instala con autenticación Windows únicamente (el usuario se autentica con sus credenciales de Windows). Se habilitó el "Modo de autenticación de Windows y SQL Server" porque el Secure Agent de Informatica necesita conectarse con un usuario y contraseña SQL dedicados — no puede usar la autenticación Windows ya que corre como un servicio independiente.

**Usuario dedicado (iics_user):** Se creó un login SQL `iics_user` con contraseña `Informatica2026!` y se le asignó el rol `db_datareader` sobre la base `Daimler_Retail_DB`. Este es un principio de seguridad importante: crear usuarios con permisos mínimos necesarios. El usuario solo puede leer datos, no modificarlos ni borrarlos. En producción, cada distribuidor tendría su propio usuario dedicado con permisos restringidos a sus datos.

Se deshabilitaron las directivas de contraseña (CHECK_POLICY = OFF) para simplificar el entorno de desarrollo.

### 2.5 Configuración de red (TCP/IP)

**¿Por qué TCP/IP?** SQL Server Express por defecto solo acepta conexiones por "Shared Memory" (comunicación dentro de la misma máquina usando memoria compartida) y "Named Pipes" (protocolo de red de Microsoft). El Secure Agent de IICS se conecta por TCP/IP, que es el protocolo estándar de red para bases de datos.

**Configuración realizada:**
- Se habilitó TCP/IP en SQL Server Configuration Manager (Protocols for SQLEXPRESS)
- Se configuró el puerto fijo 1433 en IPAll (el puerto estándar de SQL Server)
- Se eliminó la asignación de puerto dinámico (TCP Dynamic Ports = vacío) para evitar que SQL Server cambie de puerto al reiniciar
- Se creó una regla de firewall de Windows permitiendo conexiones entrantes TCP en puerto 1433

**¿Por qué puerto fijo vs dinámico?** SQL Server Express por defecto usa puertos dinámicos — cada vez que reinicia, elige un puerto diferente. Esto es problemático para IICS porque la conexión se configura una vez con un puerto específico. Un puerto fijo (1433) garantiza que la conexión siempre funcione.

---

## 3. Componente 2: Informatica IICS (Orquestador ETL)

### 3.1 ¿Qué es IICS?

Informatica Intelligent Cloud Services (IICS) es una plataforma iPaaS (Integration Platform as a Service) que permite diseñar, ejecutar y monitorear flujos de integración de datos entre sistemas heterogéneos. La plataforma tiene dos partes:

- **Cloud (portal web):** Donde se diseñan los mappings, se configuran las conexiones, y se monitorean las ejecuciones. Es la interfaz de usuario.
- **Secure Agent (local):** Un proceso que corre en la máquina del cliente y ejecuta las transformaciones. Es el "músculo" que hace el trabajo.

### 3.2 Conceptos fundamentales de IICS

#### Conexiones

Una conexión en IICS es un objeto reutilizable que encapsula todas las credenciales y parámetros necesarios para comunicarse con un sistema externo: servidor, puerto, usuario, contraseña, base de datos, schema. Una vez creada, la misma conexión se reutiliza en múltiples mappings sin necesidad de reconfigurar credenciales. Esto es especialmente importante en la arquitectura de 94 distribuidores, donde se parametrizan las conexiones por distribuidor.

En nuestro mini-proyecto configuramos dos conexiones:
- **SQL_Daimler:** Conexión a SQL Server local vía autenticación SQL
- **SF_MiniProyecto:** Conexión a Salesforce vía OAuth 2.0

#### Secure Agent

El Secure Agent es un proceso residente que se instala en la máquina del cliente (o en un servidor del distribuidor en producción). Su rol es crítico por dos razones:

1. **Ejecución local:** Lee los datos de SQL Server, aplica las transformaciones definidas en el mapping, y envía el resultado a Salesforce. La nube de Informatica solo envía las instrucciones al agente; nunca ve los datos en sí.

2. **Seguridad:** Los datos sensibles (facturas, datos de clientes, precios) nunca salen de la red local hacia los servidores de Informatica. Esto es un requisito de compliance en muchas industrias.

En la arquitectura de 94 distribuidores, cada uno tiene su propio Secure Agent. Si el agente de un distribuidor se cae, los otros 93 siguen funcionando independientemente — no hay punto único de fallo. Informatica Cloud los orquesta a todos desde un solo panel centralizado.

**Estado del agente en nuestro setup:** El Secure Agent se registró con el nombre "Solotrane" y está corriendo con todos los servicios activos. Se selecciona como Runtime Environment en ambas conexiones.

#### Mappings (Mapeos)

Un mapping es el "documento de diseño" de IICS que define el flujo de datos de principio a fin: qué fuente leer, qué transformaciones aplicar, y a qué destino escribir. Es un concepto visual — se arrastra una fuente, se conectan transformaciones intermedias, y se apunta a un destino.

En nuestro mini-proyecto, el mapping va a definir:
- **Source:** Tabla `ventas_vehiculos` de SQL Server
- **Transformaciones:** Expression (TRIM, CONCAT, REPLACE) y Lookup (a Account)
- **Target:** Objeto Opportunity en Salesforce

#### Expresiones (Expressions)

Las expresiones en IICS son funciones que transforman datos en tránsito — nunca modifican los datos originales. Se configuran dentro de un componente "Expression" en el mapping. Las funciones que usaremos:

- **TRIM(campo):** Elimina espacios al inicio y final de un string. Ejemplo: ' VIN123 ' → 'VIN123'
- **CONCAT('texto', campo):** Concatena strings. Ejemplo: CONCAT('Venta - ', vin_limpio) → 'Venta - VIN123'
- **REPLACECHR(indicador, campo, 'caracter_viejo', 'caracter_nuevo'):** Reemplaza caracteres. Ejemplo: reemplazar '_' por ' ' en 'Venta_Aprobada' → 'Venta Aprobada'
- **Hardcodes:** Asignar valores fijos. Ejemplo: 'Closed Won' para el campo StageName

#### Lookups

Un Lookup es una consulta que IICS realiza contra un sistema externo (en nuestro caso, Salesforce) para buscar registros existentes y extraer valores. Funciona como un JOIN en SQL pero entre dos sistemas diferentes.

En nuestro mini-proyecto, el Lookup busca en el objeto Account de Salesforce:
- **Condición:** Account.Name = empresa_cliente (de la tabla SQL)
- **Retorno:** Account.Id
- **Uso:** El Account.Id se mapea al campo Opportunity.AccountId, creando la relación entre la Oportunidad y la Cuenta

Esto es fundamental porque Salesforce identifica relaciones entre objetos mediante IDs internos (18 caracteres), no por nombres. Sin el Lookup, no habría forma de vincular la Oportunidad con la Cuenta correcta.

#### Taskflows

Un taskflow es una orquestación de secuencias de mappings — permite ejecutar múltiples integraciones en orden, con manejo de errores y validaciones entre etapas. En nuestro mini-proyecto no lo necesitamos (tenemos un solo mapping), pero en producción los taskflows coordinan las 7 interfaces de integración por distribuidor, ejecutándolas en secuencia y notificando si alguna falla.

### 3.3 Cuenta y configuración

Se creó una cuenta trial de Cloud Data Integration (30 días) en IICS. El conector de Salesforce no viene incluido por defecto en el trial — fue necesario habilitarlo manualmente desde Administrator → Add-On Connectors → Salesforce Connector → Start Free Trial.

Conectores disponibles en el trial: SQL Server, Flat File, Oracle, MySQL, SAP, ODBC, entre otros. Los conectores premium como Salesforce requieren activación explícita.

---

## 4. Componente 3: Salesforce Developer Edition (Destino)

### 4.1 ¿Qué es y por qué Salesforce?

Salesforce es un CRM (Customer Relationship Management) en la nube que en esta arquitectura funciona como repositorio centralizado de datos transformados. Los 94 distribuidores cargan sus datos a un solo Salesforce, donde los equipos comerciales y directivos pueden ver toda la información unificada.

Se creó una cuenta Salesforce Developer Edition, que es gratuita, sin límite de tiempo, y con funcionalidad API completa — exactamente lo que necesitamos para las integraciones.

### 4.2 Objetos configurados

**Accounts (objeto estándar):** Se crearon manualmente 3 cuentas que coinciden exactamente con los nombres de `empresa_cliente` en la tabla SQL:
- Transportes SA de CV
- Logistica Nacional SA
- Construcciones del Norte SA

Estos registros son prerequisitos para el Lookup: IICS va a buscar el Account.Id correspondiente a cada empresa_cliente. Si los nombres no coinciden exactamente, el Lookup falla y la Opportunity no se vincula.

**Opportunity (objeto estándar):** Es el destino final de los datos transformados. Los campos que recibirán datos son:
- Name (String) — Recibirá el resultado de CONCAT('Venta - ', TRIM(vin_vehiculo))
- CloseDate (Date) — Mapeado directo desde fecha_venta
- StageName (Picklist) — Hardcode: 'Closed Won'
- Amount (Currency) — Mapeado directo desde monto_total
- Description (String) — Recibirá notas_sistema con guiones bajos reemplazados por espacios
- AccountId (Reference) — Recibirá el Id obtenido del Lookup a Account

### 4.3 Autenticación OAuth 2.0

Se configuró una Connected App en Salesforce para autenticación OAuth en lugar del método simple de usuario + contraseña + security token. La decisión fue intencional para implementar la práctica de producción.

#### ¿Qué es OAuth y por qué usarlo?

OAuth 2.0 es un protocolo de autorización delegada. En lugar de compartir las credenciales personales del usuario con IICS, se crea una "tarjeta de acceso" independiente (la Connected App) que:
- No depende de la contraseña personal del usuario — si la cambia, la integración sigue funcionando
- Puede revocarse sin afectar la cuenta del usuario
- Permite controlar permisos granulares (scopes)
- Es el estándar de la industria para integraciones servidor-a-servidor

En la arquitectura de 94 distribuidores, OAuth es obligatorio. No se puede tener una integración que se caiga porque alguien cambió su contraseña.

#### Configuración de la Connected App

Se creó una External Client App llamada "IICS_Integration" en Salesforce Setup con la siguiente configuración OAuth:

- **Callback URL:** https://login.salesforce.com/services/oauth2/callback
- **OAuth Scopes:** Full access (full) + Perform requests at any time (refresh_token, offline_access)
- **PKCE:** Deshabilitado (IICS no lo soporta)
- **Refresh Token Rotation:** Deshabilitada (IICS no actualiza tokens automáticamente)

#### Proceso de obtención del Refresh Token

IICS requiere tres valores para la conexión OAuth: Consumer Key, Consumer Secret, y Refresh Token. Los primeros dos los genera Salesforce al crear la Connected App. El Refresh Token requiere un proceso de autorización manual:

1. Se abrió la URL de autorización en el navegador, pasando el client_id y los scopes requeridos
2. Salesforce pidió autorización al usuario (Allow/Deny) — se autorizó
3. Salesforce redirigió al callback URL con un authorization code temporal en la URL
4. Se intercambió el authorization code por el Refresh Token usando una llamada POST desde PowerShell al endpoint /services/oauth2/token

El Refresh Token obtenido es permanente (mientras no se revoque) y es lo que IICS usa para renovar su acceso sin intervención humana.

#### Parámetros de la conexión en IICS

- **Connection Name:** SF_MiniProyecto
- **Runtime Environment:** Solotrane (Secure Agent local)
- **Connection Type:** OAuth
- **Service URL:** https://login.salesforce.com/services/Soap/u/63.0
- **Test:** Exitoso ✅

---

## 5. Conexión SQL Server en IICS

### 5.1 Parámetros de conexión

- **Connection Name:** SQL_Daimler
- **Runtime Environment:** Solotrane
- **SQL Server Version:** más reciente disponible
- **Authentication Mode:** SQL Server Authentication
- **User Name:** iics_user
- **Password:** Informatica2026!
- **Host:** 127.0.0.1 (se usó IP en lugar de 'localhost' por compatibilidad con el Secure Agent)
- **Port:** 1433
- **Instance Name:** vacío (no es necesario al usar puerto fijo)
- **Database Name:** Daimler_Retail_DB
- **Schema:** dbo
- **Code Page:** UTF-8
- **Test:** Exitoso ✅

### 5.2 ¿Por qué 127.0.0.1 en lugar de localhost?

El Secure Agent resuelve nombres de host de forma diferente al sistema operativo. `localhost` puede resolverse como IPv6 (::1) en algunos entornos, causando problemas de conexión. Usar la IP explícita `127.0.0.1` fuerza IPv4 y evita ambigüedades.

---

## 6. Validaciones realizadas

| Componente | Validación | Resultado |
|-----------|-----------|-----------|
| SQL Server | Conexión con SSMS vía Windows Auth | ✅ |
| SQL Server | Creación de Daimler_Retail_DB con 5 registros | ✅ |
| SQL Server | Verificación de trampas (espacios y guiones bajos visibles) | ✅ |
| SQL Server | Conexión con usuario iics_user vía SQL Auth | ✅ |
| SQL Server | Puerto TCP 1433 escuchando (Test-NetConnection) | ✅ |
| IICS | Secure Agent corriendo con todos los servicios | ✅ |
| IICS | Conexión SQL Server (SQL_Daimler) - Test exitoso | ✅ |
| IICS | Conexión Salesforce OAuth (SF_MiniProyecto) - Test exitoso | ✅ |
| Salesforce | Developer Edition activa | ✅ |
| Salesforce | 3 Accounts creadas con nombres exactos | ✅ |
| Salesforce | Connected App OAuth configurada | ✅ |
| Salesforce | Refresh Token generado y validado | ✅ |

---

## 7. Pendiente: Mapping y Transformaciones

Lo que resta para completar el mini-proyecto (estimado: 1-2 horas):

1. Crear un Mapping en IICS Data Integration con:
   - **Source:** ventas_vehiculos (vía conexión SQL_Daimler)
   - **Expression transformation:** TRIM(vin_vehiculo), CONCAT('Venta - ', vin_limpio), REPLACECHR(1, notas_sistema, '_', ' '), Hardcode 'Closed Won'
   - **Lookup transformation:** Account.Name = empresa_cliente → retorna Account.Id
   - **Target:** Opportunity (vía conexión SF_MiniProyecto)
2. Crear un Mapping Task para ejecutar el mapping
3. Ejecutar la tarea y verificar:
   - Log con 5 registros en Success
   - Opportunities creadas en Salesforce con nombres limpios, descripciones sin guiones bajos, y vinculadas correctamente a sus Accounts

---

## 8. Consideraciones para la arquitectura de 94 distribuidores

El mini-proyecto fue diseñado como una versión mínima pero arquitectónicamente consistente con la solución de producción. Las principales diferencias al escalar serían:

- **Base de datos por distribuidor:** Cada uno tendría su propia base SQL Server (o exportaciones CSV de SAP) con la misma estructura de tablas pero con su propio DistribuidorID
- **Secure Agent por distribuidor:** Cada distribuidor instala su propio agente para aislamiento y redundancia
- **Conexiones parametrizadas:** Las conexiones en IICS se parametrizan por distribuidor, permitiendo reutilizar el mismo mapping con diferentes fuentes
- **Taskflows:** Orquestarían múltiples mappings (las 7 interfaces de integración) en secuencia por distribuidor
- **External IDs para UPSERT:** En producción se usarían External IDs en Salesforce para hacer UPSERT (update + insert) en lugar de INSERT, evitando duplicados en ejecuciones repetidas
- **Connected App OAuth:** Ya implementada en el mini-proyecto, lista para producción

---

## Sesión 13 de Mayo de 2026 — Construcción del Mapping, Task y Verificación en Salesforce

### Resumen de la sesión

Se completó el pipeline ETL de extremo a extremo. Se construyó el Mapping en IICS con todas las transformaciones requeridas, se creó y ejecutó la Mapping Task, y se verificó la carga exitosa de 5 Opportunities en Salesforce.

---

### 9. Mapping: MAP_VentasVehiculos_a_Opportunity

#### 9.1 ¿Qué es un Mapping en IICS?

Un Mapping en Informatica es la definición visual del flujo de datos. Es la "receta" que le dice a IICS qué leer, cómo transformarlo y dónde escribirlo. El Mapping por sí solo no ejecuta nada — es solo la definición. Para ejecutarlo, se envuelve en una Mapping Task (ver sección 10).

El flujo construido fue:

```
Source (SQL Server: ventas_vehiculos)
        ↓
Expression (LTRIM/RTRIM + CONCAT + REPLACECHR + Hardcode)
        ↓
Lookup (Salesforce Account → busca AccountId por nombre)
        ↓
Router (separa registros válidos de inválidos)
        ↓
Target (Salesforce: Opportunity) ← solo recibe registros válidos
```

---

#### 9.2 Transformación 1: Source Qualifier

El Source Qualifier es la primera transformación del flujo. Representa la query SQL que IICS ejecuta contra la base de datos. No es solo un bloque de lectura — internamente genera un SELECT con todas las columnas configuradas.

**Configuración:**
- Connection: SQL_Daimler (SQL Server)
- Object Type: Single Object
- Object: ventas_vehiculos

**Campos detectados automáticamente (con tipos IICS):**

| Campo | Tipo IICS | Precisión |
|---|---|---|
| id_venta | string | 50 |
| vin_vehiculo | string | 50 |
| empresa_cliente | string | 100 |
| fecha_venta | date/time | 29 |
| monto_total | decimal | 10,2 |
| notas_sistema | string | 255 |

IICS traduce los tipos de SQL Server a su propio sistema de tipos internos. Los tipos son compatibles con los tipos destino de Salesforce — IICS maneja la conversión implícita.

---

#### 9.3 Transformación 2: Expression

El Expression es el corazón de la limpieza. Procesa cada fila individualmente y crea campos calculados nuevos. Los campos originales no se modifican — se crean campos nuevos con el resultado de las funciones.

**Campos calculados creados:**

| Campo nuevo | Expresión | Propósito |
|---|---|---|
| vin_limpio | `LTRIM(RTRIM(vin_vehiculo))` | Elimina espacios al inicio y fin del VIN |
| opp_name | `CONCAT('Venta - ', LTRIM(RTRIM(vin_vehiculo)))` | Construye el nombre de la Opportunity |
| descripcion | `REPLACECHR(0, notas_sistema, '_', ' ')` | Reemplaza guiones bajos por espacios |
| stage_name | `'Closed Won'` | Hardcode del valor fijo para StageName |

**Nota técnica importante:** En Informatica IICS, la función `TRIM()` estándar no existe como función directa. Las funciones correctas son `LTRIM()` (elimina espacios izquierda) y `RTRIM()` (elimina espacios derecha). Para eliminar ambos lados se anidan: `LTRIM(RTRIM(campo))`.

**Nota adicional:** Los campos calculados dentro de un mismo Expression no pueden referenciarse entre sí. Por eso `opp_name` repite el LTRIM/RTRIM en lugar de referenciar `vin_limpio`. Para encadenar transformaciones se anidan las funciones directamente.

**Hardcode de StageName:** Los valores literales se expresan con comillas simples en IICS: `'Closed Won'`. IICS interpreta el texto entre comillas simples como un valor constante, no como un nombre de campo.

---

#### 9.4 Transformación 3: Lookup

El Lookup resuelve el problema fundamental de las relaciones en Salesforce: los objetos se vinculan por IDs internos (18 caracteres), no por nombres. La tabla SQL tiene el nombre de la empresa (`empresa_cliente`), pero Salesforce Opportunity necesita el `AccountId`.

El Lookup pausa el flujo, consulta Salesforce Account, y trae el Id correspondiente.

**Configuración:**
- Connection: SF_MiniProyecto (Salesforce)
- Lookup Object: Account
- Multiple Matches: Return any row

**Condición (configurada automáticamente por IICS):**

| Lookup Field | Operador | Incoming Field |
|---|---|---|
| Name | = | empresa_cliente |

**Return Fields:** Solo `Id` (se desmarcaron los otros 67 campos de Account para optimizar la consulta).

**Comportamiento si no encuentra coincidencia:** Devuelve NULL en el campo Id. Esto lo maneja el Router en el siguiente paso.

---

#### 9.5 Transformación 4: Router

El Router es el diferenciador de buenas prácticas en este proyecto. Evalúa cada fila y la manda a uno de dos grupos según una condición, funcionando como un IF/ELSE en el flujo de datos.

**Grupos configurados:**

| Grupo | Condición | Comportamiento |
|---|---|---|
| Validos | `NOT ISNULL(Id)` | El Lookup encontró un AccountId → va al Target |
| DEFAULT1 | (todo lo demás) | El Lookup no encontró Account → se descarta |

**¿Por qué es importante?** Sin Router, si el Lookup no encuentra la cuenta, IICS intenta insertar la Opportunity con `AccountId = NULL` y Salesforce rechaza el registro con un error. Con Router, los registros problemáticos se separan antes de llegar a Salesforce, evitando errores en el log y manteniendo la integridad de los datos.

**Conexión de salida:** Solo el grupo `Validos` se conectó al Target. `DEFAULT1` queda sin conexión — los registros que caen ahí simplemente no se procesan.

---

#### 9.6 Transformación 5: Target (Salesforce Opportunity)

El Target define el destino final y el modo de escritura.

**Configuración:**
- Connection: SF_MiniProyecto (Salesforce)
- Object: Opportunity
- Operation: Insert

**Field Mapping final:**

| Campo Salesforce Opportunity | Campo origen | Tipo de mapeo |
|---|---|---|
| Name | opp_name | Calculado (Expression) |
| AccountId | Id | Lookup (Account) |
| CloseDate | fecha_venta | Directo (SQL) |
| Amount | monto_total | Directo (SQL) |
| Description | descripcion | Calculado (Expression) |
| StageName | stage_name | Hardcode (Expression) |

---

### 10. Mapping Task: TASK_VentasVehiculos_a_Opportunity

#### 10.1 ¿Qué es una Mapping Task?

La Mapping Task es el componente ejecutor. Toma un Mapping ya definido y le agrega configuración de runtime: con qué Secure Agent corre, parámetros de ejecución, y opcionalmente un schedule. La separación entre Mapping (lógica) y Task (ejecución) permite reutilizar el mismo Mapping con diferentes configuraciones.

**Configuración:**
- Name: TASK_VentasVehiculos_a_Opportunity
- Runtime Environment: Solotrane (Secure Agent local)
- Mapping: MAP_VentasVehiculos_a_Opportunity
- Runtime Options: todas por defecto (ejecución manual, sin schedule)

---

### 11. Ejecución y Resultados

#### 11.1 Estado del Secure Agent

Verificado antes de correr la Task:

| Servicio | Estado |
|---|---|
| Data Integration Server | ✅ Up and Running |
| OI Data Collector | ✅ Up and Running |
| Common Integration Components | ⚠️ Error (no afecta ETL básico) |
| Mass Ingestion | ✅ Up and Running |

El servicio crítico para este proyecto es **Data Integration Server** — estaba Up and Running.

#### 11.2 Log de ejecución (My Jobs)

| Campo | Valor |
|---|---|
| Instance Name | TASK_VentasVehiculos_a_Opportunity |
| Start Time | May 13, 2026, 8:07 AM |
| End Time | May 13, 2026, 8:08 AM |
| Rows Processed | **5** |
| Status | **✅ Success** |

#### 11.3 Verificación en Salesforce

Se verificaron las 5 Opportunities creadas en Salesforce:

| # | Opportunity Name | Account | Amount | Close Date |
|---|---|---|---|---|
| 1 | Venta - VIN111222333 | Logistica Nacional SA | $890,000 | 8/5/2026 |
| 2 | Venta - VIN123456789 | Transportes SA de CV | $485,000 | 5/5/2026 |
| 3 | Venta - VIN444555666 | Construcciones del Norte SA | $615,000 | 9/5/2026 |
| 4 | Venta - VIN555888222 | Transportes SA de CV | $530,000 | 7/5/2026 |
| 5 | Venta - VIN987654321 | Logistica Nacional SA | $720,000 | 6/5/2026 |

**Validaciones confirmadas:**
- ✅ Nombres con formato `Venta - VIN...` — LTRIM/RTRIM funcionó correctamente
- ✅ VINs sin espacios (incluyendo los 2 registros con trampas intencionales)
- ✅ Todas las Opportunities vinculadas a sus Accounts correspondientes — Lookup funcionó
- ✅ StageName = `Closed Won` en todas — Hardcode funcionó
- ✅ Amount y CloseDate mapeados correctamente desde SQL
- ✅ Stage mostrado como `Closed Won` en la barra de progreso de Salesforce

---

### 12. Decisiones de arquitectura tomadas y justificación

#### 12.1 Flujo simple vs. arquitectura de 3 capas

Se evaluó implementar una arquitectura de 3 capas (Landing → Cleansing → Load) vs. un flujo simple en un solo Mapping. Se eligió el flujo simple por las siguientes razones:

1. **Scope del requerimiento:** Los criterios de aceptación piden exactamente un flujo Source → Transform → Target. Las 3 capas implicarían tablas intermedias (`stg_`, `clean_`, `err_`) y campos adicionales (`load_timestamp`, `is_valid`, `error_reason`) que están fuera del requerimiento.

2. **Riesgo operativo:** La demo es en vivo el viernes. Más capas = más puntos de fallo potenciales en la demo.

3. **Diferenciador elegido:** En lugar de las 3 capas completas, se implementó un **Router con validación** dentro del Mapping simple. Agrega criterio de producción (separar registros válidos de inválidos) sin incrementar la complejidad operativa.

**Arquitectura de 3 capas en producción (para referencia):** En un entorno productivo con 94 distribuidores, la arquitectura correcta sería:
- **Capa 1 — Landing:** Leer crudo de SQL y escribir a staging table sin transformar
- **Capa 2 — Cleansing:** Leer staging, aplicar transformaciones, separar válidos/inválidos
- **Capa 3 — Load:** Leer datos limpios, hacer Lookup, escribir a Salesforce
- **Taskflow:** Orquestar las 3 capas en orden con manejo de errores

#### 12.2 LTRIM/RTRIM en lugar de TRIM

IICS no tiene una función `TRIM()` directa. Las funciones correctas son `LTRIM()` y `RTRIM()`. Para eliminar espacios en ambos extremos se anidan: `LTRIM(RTRIM(campo))`. Esto fue descubierto durante la implementación — el validador de expresiones de IICS rechazó `TRIM(vin_vehiculo)` con "invalid function reference".

#### 12.3 Hardcode de StageName desde Expression

IICS no permite asignar valores hardcode directamente desde el Field Mapping del Target. La forma correcta es crear un campo calculado en el Expression con la expresión `'Closed Won'` (valor literal entre comillas simples) y mapearlo al campo destino.

---

### 13. Validaciones finales del mini-proyecto

| Criterio de aceptación | Estado |
|---|---|
| Secure Agent Up and Running | ✅ |
| Tabla SQL con 5 registros y trampas visibles | ✅ |
| Task corrida en vivo | ✅ |
| Log con 5 registros en Success | ✅ |
| Opportunities con nombres limpios (sin espacios) | ✅ |
| Descriptions sin guiones bajos | ✅ |
| Opportunities vinculadas a Accounts via Lookup | ✅ |
| StageName = Closed Won | ✅ |

**Estado del proyecto: COMPLETO ✅**

---

## Sesión 14 de Mayo de 2026 — Integración con Git y Salesforce DX

### Resumen de la sesión

Se integró el proyecto completo con Git para control de versiones, tal como fue solicitado en la última reunión. Se creó un repositorio unificado que incluye los scripts SQL, la documentación técnica, y la metadata de Salesforce extraída con Salesforce CLI (SFDX). Se versionó la configuración de los objetos Opportunity y Account directamente desde la org de Salesforce.

---

### 14. Control de versiones con Git

#### 14.1 ¿Qué es Git y por qué integrarlo?

Git es un sistema de control de versiones distribuido que registra el historial de cambios de los archivos del proyecto. En lugar de mantener carpetas como `ETL_v1`, `ETL_v2_final`, Git lleva ese registro automáticamente: quién cambió qué, cuándo, y por qué.

Razones para integrarlo en este proyecto:

- **Trazabilidad:** Si mañana cambian la lógica del mapping o los campos de Salesforce, queda registrado quién hizo el cambio y se puede revertir si algo se rompe.
- **Colaboración:** Si otro miembro del equipo necesita trabajar en el ETL de otro distribuidor, puede tomar este trabajo como base.
- **Estándar profesional:** En equipos de datos e integración, tener el código en Git es práctica básica esperada.

#### 14.2 ¿Qué del proyecto se versiona en Git?

| Componente | ¿Entra en Git? | Formato |
|---|---|---|
| Scripts SQL (DDL, DML, usuarios) | ✅ Sí | Archivos `.sql` |
| Documentación técnica | ✅ Sí | Archivo `.md` (Markdown) |
| Metadata de Salesforce (objetos, Connected App) | ✅ Sí | Archivos `.xml` vía Salesforce DX |
| Configuración visual de IICS (mappings, tasks) | ❌ No — se configura en la UI de IICS | Documentado en este `.md` |
| Datos (registros de Account, Opportunity) | ❌ No — son data, no configuración | N/A |
| Credenciales (tokens, secrets, passwords) | ❌ Nunca | Excluidos vía `.gitignore` |

#### 14.3 Estructura del repositorio

```
mini-proyecto-etl/
├── salesforce/                          ← Proyecto SFDX generado con sf project generate
│   ├── force-app/
│   │   └── main/
│   │       └── default/
│   │           └── objects/
│   │               ├── Opportunity/     ← Metadata del objeto Opportunity
│   │               └── Account/         ← Metadata del objeto Account
│   ├── manifest/
│   │   └── package.xml                  ← Define qué metadata bajar del org
│   ├── config/
│   │   └── project-scratch-def.json
│   └── sfdx-project.json
├── sql/
│   ├── 01_crear_base_y_tabla.sql        ← Crea Daimler_Retail_DB y ventas_vehiculos
│   ├── 02_insertar_datos.sql            ← 5 registros con trampas intencionales
│   └── 03_crear_usuario_iics.sql        ← Usuario iics_user (db_datareader)
├── docs/
│   └── documentacion_tecnica.md         ← Este archivo
├── README.md                            ← Resumen del proyecto para GitHub
└── .gitignore                           ← Excluye credenciales, backups, logs
```

---

### 15. Salesforce DX: Versionando la configuración de Salesforce

#### 15.1 ¿Qué es Salesforce DX?

Salesforce DX es el conjunto de herramientas de desarrollo de Salesforce que permite extraer la configuración (metadata) de una org como archivos XML, versionarlos en Git, y desplegarlos a otras orgs. La herramienta principal es Salesforce CLI (comando `sf`).

La metadata es la "configuración como código": cada objeto, campo, layout, Connected App, etc. tiene una representación en archivos XML que se puede versionar.

#### 15.2 Herramientas utilizadas

- **Salesforce CLI:** versión 2.109.6 (instalada previamente)
- **Comando principal:** `sf retrieve metadata` — descarga metadata del org como archivos XML
- **Autenticación:** `sf org login web` — autoriza la CLI contra la org vía navegador

#### 15.3 Proceso realizado

**Paso 1 — Crear proyecto SFDX:**

```powershell
cd ~\Desktop\mini-proyecto-etl
sf project generate --name salesforce
```

Esto generó la estructura estándar de SFDX dentro de la carpeta `salesforce/`.

**Paso 2 — Autorizar la org:**

```powershell
sf org login web --alias mi-dev-org --instance-url https://login.salesforce.com
```

Se autorizó la org `00Dg500000A12N0EAJ` con el usuario `spinellimateoagustin.5c2c32cbe590@agentforce.com`.

**Paso 3 — Definir package.xml:**

Se creó `manifest/package.xml` especificando la metadata a extraer:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<Package xmlns="http://soap.sforce.com/2006/04/metadata">
  <types>
    <members>Opportunity</members>
    <name>CustomObject</name>
  </types>
  <types>
    <members>Account</members>
    <name>CustomObject</name>
  </types>
  <version>63.0</version>
</Package>
```

**Nota sobre la Connected App:** La External Client App `IICS_Integration` (API Name: `IICS_Integration`) no pudo incluirse en el retrieve porque el tipo de metadata `ExternalClientApp` aún no está soportado por el registry de Salesforce CLI (versión 2.109.6). La configuración de la Connected App queda documentada en la sección 4.3 de este documento.

**Paso 4 — Retrieve de metadata:**

```powershell
cd salesforce
sf retrieve metadata --manifest manifest/package.xml --target-org mi-dev-org
```

Se descargaron exitosamente los archivos XML de los objetos Opportunity y Account, incluyendo sus list views, web links, y configuración de campos.

**Paso 5 — Inicializar Git y primer commit:**

```powershell
cd ..
git init
git add .
git commit -m "feat: metadata inicial - Opportunity, Account desde Salesforce"
```

#### 15.4 Flujo de trabajo para cambios futuros

Cada vez que se modifique algo en Salesforce (agregar un campo, cambiar un layout):

```powershell
cd salesforce
sf retrieve metadata --manifest manifest/package.xml --target-org mi-dev-org
cd ..
git add .
git commit -m "feat: descripción del cambio"
git push
```

Y para desplegar metadata desde Git hacia otro org (por ejemplo, un sandbox):

```powershell
cd salesforce
sf deploy metadata --manifest manifest/package.xml --target-org otro-org
```

---

### 16. Validaciones de la integración con Git

| Criterio | Estado |
|---|---|
| Proyecto SFDX creado con estructura estándar | ✅ |
| Org autorizada vía sf org login web | ✅ |
| Metadata de Opportunity y Account extraída | ✅ |
| Scripts SQL versionados (3 archivos) | ✅ |
| Documentación técnica incluida en el repo | ✅ |
| Primer commit realizado | ✅ |
| Repositorio listo para subir a GitHub | ✅ |

**Estado de la integración con Git: COMPLETO ✅**

