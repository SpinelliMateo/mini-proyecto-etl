/* ============================================================================
   04_crear_clientes_personas.sql
   Mini Proyecto ETL  —  Flujo de Person Accounts
   ----------------------------------------------------------------------------
   Crea la tabla dbo.clientes_personas en Daimler_Retail_DB y carga 25 registros
   de prueba con nombres argentinos para el mapping MAP_person_accounts.

   Clasificacion por longitud de RFC:
     - 13 caracteres  -> persona fisica  (se divide nombre en FirstName/LastName)
     - 12 caracteres  -> persona moral   (va entero a Name)

   El External ID del upsert es:
     combination_id = id_distribuidor + rfc + codigo_postal
   ============================================================================ */

USE Daimler_Retail_DB;
GO

CREATE TABLE clientes_personas (
    id_cliente      VARCHAR(10),
    nombre_cliente  VARCHAR(100),
    rfc             VARCHAR(13),
    codigo_postal   VARCHAR(5),
    id_distribuidor VARCHAR(10)
);
GO

INSERT INTO clientes_personas VALUES
-- Personas fisicas - 3 palabras (lo mas comun en AR: nombre + segundo nombre + apellido)
('C001', 'MARIA JOSE FERNANDEZ',               'FEJM920315KK7', '1425', '170'),
('C002', 'JUAN PABLO RODRIGUEZ',               'ROJP850601PP2', '1900', '171'),
('C003', 'ANA LAURA GONZALEZ',                 'GOAL780923RR5', '5000', '172'),
('C004', 'LUIS ALBERTO MARTINEZ',              'MALA910210SS1', '2000', '173'),
('C005', 'CARLOS ANDRES LOPEZ',                'LOCA880430NN3', '3000', '174'),
('C006', 'VIRGINIA ELENA PEREYRA',             'PEVE940718MM9', '1000', '175'),
('C007', 'DIEGO HERNAN SUAREZ',                'SUDH720910KL2', '6000', '176'),
('C008', 'NATALIA BELEN ROMERO',               'RONB990825CC8', '4400', '177'),
('C009', 'FACUNDO NICOLAS ACOSTA',             'ACFN880101DD2', '3200', '178'),
('C010', 'VALENTINA LUCIA GIMENEZ',            'GIVL010203EE5', '1640', '179'),

-- Personas fisicas - 2 palabras (nombre + apellido, tambien comun en AR)
('C011', 'MARTIN ALVAREZ',                     'ALVM651204BB6', '1700', '180'),
('C012', 'FLORENCIA CASTRO',                   'CAFF850312HJ4', '1414', '181'),
('C013', 'SEBASTIAN TORRES',                   'TOSE780423DD3', '1602', '182'),
('C014', 'CAMILA SOSA',                        'SOSC030101FF7', '3400', '183'),

-- Personas fisicas - 4 palabras (menos comun: nombre + segundo nombre + apellido paterno + materno)
('C015', 'MARIA VICTORIA GARCIA MORALES',      'GAMV920501GG8', '1428', '184'),
('C016', 'JOSE LUIS BLANCO HERRERA',           'BLJL910210HH9', '5500', '185'),

-- Personas fisicas - datos sucios (espacios dobles y en los extremos)
('C017', ' LUCAS  BENITEZ VARGAS ',            'BEVL780423II3', '2200', '186'),
('C018', '  SOFIA  MENDOZA  ',                 'MESO990825JJ4', '1870', '187'),

-- Persona fisica - 1 palabra (edge case: LastName es obligatorio en Person Account)
('C019', 'CHER',                               'CHXX600816KK1', '1000', '188'),

-- Personas morales (RFC 12 chars - no se dividen, van enteras a Name)
('C020', 'AUTOMOTORES DEL PLATA SA',           'ADP900101AAA',  '1640', '189'),
('C021', 'GRUPO NORDELTA SRL',                 'GNO851215BBB',  '1670', '190'),
('C022', 'DISTRIBUIDORA PATAGONICA SC',        'DPA991230CCC',  '9400', '191'),
('C023', 'CONCESIONARIA BELGRANO SA',          'CBE870520DDD',  '1426', '192'),

-- Duplicados intencionales (mismo combination_id) para probar la deduplicacion
('C024', 'GRUPO NORDELTA SRL',                 'GNO851215BBB',  '1670', '190'),  -- duplica C021
('C025', 'JUAN PABLO RODRIGUEZ',               'ROJP850601PP2', '1900', '171');  -- duplica C002
GO

/* ----------------------------------------------------------------------------
   Verificacion de duplicados por combination_id
   Debe devolver 2 filas:
     171ROJP850601PP21900  -> 2   (JUAN PABLO RODRIGUEZ)
     190GNO851215BBB1670   -> 2   (GRUPO NORDELTA SRL)
   ---------------------------------------------------------------------------- */

SELECT
    LTRIM(RTRIM(id_distribuidor)) + LTRIM(RTRIM(rfc)) + LTRIM(RTRIM(codigo_postal)) AS combination_id,
    COUNT(*) AS cantidad
FROM dbo.clientes_personas
GROUP BY
    LTRIM(RTRIM(id_distribuidor)) + LTRIM(RTRIM(rfc)) + LTRIM(RTRIM(codigo_postal))
HAVING COUNT(*) > 1;
GO
