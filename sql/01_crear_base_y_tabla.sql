-- Script 1: Crear base de datos y tabla de ventas
-- Ejecutar desde SSMS conectado a localhost\SQLEXPRESS con Windows Auth

CREATE DATABASE Daimler_Retail_DB;
GO

USE Daimler_Retail_DB;
GO

CREATE TABLE ventas_vehiculos (
    id_venta         VARCHAR(50)     PRIMARY KEY,
    vin_vehiculo     VARCHAR(50)     NOT NULL,
    empresa_cliente  VARCHAR(100)    NOT NULL,
    fecha_venta      DATE            NOT NULL,
    monto_total      DECIMAL(10,2)   NOT NULL,
    notas_sistema    VARCHAR(255)    NULL
);
GO