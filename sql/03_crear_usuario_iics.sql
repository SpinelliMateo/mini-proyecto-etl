-- Script 3: Crear usuario dedicado para IICS
-- Prerequisito: Habilitar autenticacion mixta en SSMS
-- (Click derecho servidor > Properties > Security > SQL Server and Windows Auth)

CREATE LOGIN iics_user
WITH PASSWORD = 'Informatica2026!',
     CHECK_POLICY = OFF,
     CHECK_EXPIRATION = OFF;
GO

USE Daimler_Retail_DB;
GO

CREATE USER iics_user FOR LOGIN iics_user;
GO

ALTER ROLE db_datareader ADD MEMBER iics_user;
GO