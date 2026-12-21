# Instalación de una base Nicole nueva y vacía

El bootstrap SQLCMD crea una base inexistente y todos los objetos del esquema sin insertar filas. Solo admite una instalación nueva; no ofrece migración ni actualización in-place de bases existentes.

## Precondiciones y ejecución

El DBA debe disponer de una instancia SQL Server desechable o destino aprobado, permisos para crear bases y objetos, y SQLCMD (o SSMS en SQLCMD Mode). Revise y cambie `DatabaseName` en `database/00-create-empty-database.sql` a un nombre inexistente. Desde la raíz del repositorio ejecute, por ejemplo:

```powershell
sqlcmd -S <servidor> -E -b -f 65001 -i database/00-create-empty-database.sql
```

En SSMS active SQLCMD Mode y ejecute el archivo desde la raíz del repositorio para resolver los `:r`. El script usa `master`, falla si la base existe y detiene el proceso ante errores; una instalación fallida puede dejar una base parcial que el DBA debe revisar. El bootstrap no ejecuta semillas ni la regla optativa de nombre de usuario único.

## Semillas de referencia opcionales

Una vez creado el esquema, y solo cuando se desee inicializar la aplicación, el DBA ejecuta en la base recién creada, en este orden:

1. `database/seeds/00-seed-base-catalogs.sql` (estados, tipos de identificación y `PersonType` N/J/P).
2. `database/seeds/01-seed-base-permissions.sql` (permisos base).
3. `database/seeds/20260905_003_centralizar_registro_global_clientes_permissions.sql` (permisos de clientes).

Por ejemplo, ejecutar cada archivo con `sqlcmd -S <servidor> -E -b -f 65001 -d <base> -i <archivo>`. Estas semillas insertan datos y no forman parte del bootstrap vacío. El DBA debe verificar el esquema, las semillas, las restricciones, los índices y los permisos en SQL Server antes de desplegar.
