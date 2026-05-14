-- Script 2: Insertar datos de prueba
-- VTA-001 y VTA-003 tienen espacios intencionales en vin_vehiculo (trampas para LTRIM/RTRIM)
-- Todos los registros tienen guiones bajos en notas_sistema (trampa para REPLACECHR)

USE Daimler_Retail_DB;
GO

INSERT INTO ventas_vehiculos (id_venta, vin_vehiculo, empresa_cliente, fecha_venta, monto_total, notas_sistema)
VALUES
    ('VTA-001', ' VIN123456789 ',    'Transportes SA de CV',        '2026-05-05', 485000.00, 'Venta_Aprobada_Por_Gerencia'),
    ('VTA-002', 'VIN987654321',      'Logistica Nacional SA',       '2026-05-06', 720000.00, 'Pago_Contado_Verificado'),
    ('VTA-003', ' VIN111222333 ',    'Logistica Nacional SA',       '2026-05-08', 890000.00, 'Financiamiento_Aprobado'),
    ('VTA-004', 'VIN444555666',      'Construcciones del Norte SA', '2026-05-09', 615000.00, 'Entrega_Programada_Lunes'),
    ('VTA-005', 'VIN555888222',      'Transportes SA de CV',        '2026-05-07', 530000.00, 'Venta_Flotilla_Descuento');
GO