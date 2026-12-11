# ada-sqlite-thin

A standalone, embeddable thin Ada wrapper (`Ada_Sqlite_Thin`) around the vendored SQLite3 amalgamation (`vendor/sqlite-amalgamation-3550000`).

- **SQLite version**: `3.55.0` (`3055000`)
- **Wrapper license**: BSD Zero Clause (`0BSD`) — see [LICENSE](LICENSE).
- **SQLite license**: Public Domain (`blessing`) — see [vendor/manifest.toml](vendor/manifest.toml) for version metadata, SHA-256 checksums, and full license text.

## Integration

### Via GPRbuild (recommended for direct embedding)

Add `ada_sqlite_thin.gpr` to your project file (either by relative path or via `GPR_PROJECT_PATH`):

```ada
with "path/to/ada-sqlite-thin/ada_sqlite_thin.gpr";

project My_App is
   for Source_Dirs use ("src");
   for Main use ("main.adb");
end My_App;
```

`ada_sqlite_thin.gpr` compiles the vendored `sqlite3.c` amalgamation directly (with `SQLITE_THREADSAFE=1`, `SQLITE_ENABLE_FTS5`, `SQLITE_ENABLE_RTREE`, `SQLITE_OMIT_LOAD_EXTENSION`, `SQLITE_OMIT_DEPRECATED`, and `SQLITE_DEFAULT_WAL_SYNCHRONOUS=1`) and exports `-lpthread -lm` via `Linker_Options`, so consuming projects do not need a system `libsqlite3` installed or extra linker flags.

Optional scenario variables:

- `ADA_SQLITE_THIN_LIBRARY_TYPE` (or `LIBRARY_TYPE`): `static` (default), `static-pic`, `relocatable`
- `ADA_SQLITE_THIN_BUILD_MODE`: `dev` (default), `release`

Example builds:

```sh
gprbuild -P ada_sqlite_thin.gpr
gprbuild -P ada_sqlite_thin.gpr -XADA_SQLITE_THIN_LIBRARY_TYPE=relocatable
gprbuild -P ada_sqlite_thin.gpr -XADA_SQLITE_THIN_BUILD_MODE=release
```

### Via Alire

In your consuming crate:

```sh
alr with ada_sqlite_thin --use=/path/to/ada-sqlite-thin
alr build
```

## Quick Example

```ada
with Interfaces;
with Ada_Sqlite_Thin; use Ada_Sqlite_Thin;

procedure Example is
   DB   : DB_Descriptor := null;
   Stmt : Sql_Statement := null;
   Rc   : Integer;
begin
   Open (DB, "example.db");
   Exec (DB, "CREATE TABLE IF NOT EXISTS items (id INTEGER PRIMARY KEY, name TEXT);");

   Prepare (DB, "INSERT INTO items (name) VALUES (:name);", Stmt);
   Bind (Stmt, "name", String'("widget"));
   Rc := Step (Stmt);
   Finalize (Stmt);

   Prepare (DB, "SELECT id, name FROM items;", Stmt);
   while Step (Stmt) = SQLITE_ROW loop
      declare
         Id   : constant Interfaces.Integer_64 := Column (Stmt, 0);
         Name : constant String := Column (Stmt, 1);
      begin
         null;
      end;
   end loop;
   Finalize (Stmt);

   Backup (DB, "example_backup.db");
   Close (DB);
end Example;
```

## Running Tests

```sh
gprbuild -P tests/ada_sqlite_thin_tests.gpr
./tests/bin/test_ada_sqlite_thin
```

## Features & Design Highlights

- **Compatibility alias**: `Sqlite3_Interface` is provided as a renaming package (`package Sqlite3_Interface renames Ada_Sqlite_Thin;`) for drop-in compatibility with code using `with Sqlite3_Interface;`.
- **ABI-accurate C bindings** (`Ada_Sqlite_Thin.Raw`):
  - Directly maps `sqlite3.h` signatures (`System.Address` / `Interfaces.C.int`, opaque `limited record` handles) and uses stack-allocated `Interfaces.C.To_C` strings instead of heap allocations.
- **Native online backup**: Implemented `Backup` directly via `sqlite3_backup_init`, `sqlite3_backup_step`, and `sqlite3_backup_finish` with retry handling for `SQLITE_BUSY` / `SQLITE_LOCKED`.
- **Complete & binary-safe binding/columns**:
  - Positional (`1`-based) and named (`":"`, `"@"`, `"$"`, `"?"`, or unprefixed) `Bind` overloads for `Integer`, `Interfaces.Integer_64`, `Float`, `Interfaces.IEEE_Float_64`, `Boolean`, `String`, `Unbounded_String`, `Blob`, plus `Bind_Null`.
  - Preserves empty `String` / `Blob` (`N_Bytes = 0` with non-null address) separately from SQL `NULL`, as well as embedded `NUL` bytes.
  - `Column` overloads (`0`-based) for `Integer`, `Interfaces.Integer_64`, `Interfaces.Unsigned_64`, `Interfaces.Unsigned_32`, `Float`, `Interfaces.IEEE_Float_64`, `Boolean`, `Blob`, `String`, and `Unbounded_String`, plus `Column_Count`, `Column_Name`, `Column_Type`, `Column_Bytes`, and `Is_Null`.
- **Resource & error-handling safety**:
  - `Open` and `Open_V2` (with `SQLITE_OPEN_*` flags) clean up partially opened handles on failure and configure `busy_timeout`. When `Open` is called with `Reset_On_Error => True`, recovery only triggers on `SQLITE_CORRUPT` / `SQLITE_NOTADB` and deletes/recreates the database file (and WAL/SHM/journal sidecars) instead of touching files on other open errors.
  - `Close` and `Finalize` are idempotent on `null` and always reset the handle to `null`.
  - `Step` raises `SQL_Constraint_Error` on constraint violations and `SQLITE_ERROR_E` with detailed error context on failures (handling extended result codes via `mod 256`); `Step_Raw` provides non-raising stepping.
  - `Reset` safely resets statements even after failed steps, and diagnostics helpers (`Get_Last_Sql_Error`, `Err_Code`, `Extended_Err_Code`, `Changes`, `Last_Insert_Rowid`, `Lib_Version`, `Lib_Version_Number`, `Threadsafe`) expose connection and library state.
