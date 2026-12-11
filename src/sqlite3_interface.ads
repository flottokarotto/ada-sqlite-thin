--------------------------------------------------------------------------------
--  Thin Ada wrapper for SQLite3 (vendored amalgamation)
--  SPDX-License-Identifier: 0BSD
--------------------------------------------------------------------------------

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces;
with Interfaces.C;

package Sqlite3_Interface is

   --  SQLite result codes (primary)
   SQLITE_OK         : constant := 0;    --  Successful result
   SQLITE_ERROR      : constant := 1;    --  Generic error
   SQLITE_INTERNAL   : constant := 2;    --  Internal logic error in SQLite
   SQLITE_PERM       : constant := 3;    --  Access permission denied
   SQLITE_ABORT      : constant := 4;    --  Callback routine requested an abort
   SQLITE_BUSY       : constant := 5;    --  The database file is locked
   SQLITE_LOCKED     : constant := 6;    --  A table in the database is locked
   SQLITE_NOMEM      : constant := 7;    --  A malloc() failed
   SQLITE_READONLY   : constant := 8;    --  Attempt to write a readonly database
   SQLITE_INTERRUPT  : constant := 9;    --  Operation terminated by sqlite3_interrupt()
   SQLITE_IOERR      : constant := 10;   --  Some kind of disk I/O error occurred
   SQLITE_CORRUPT    : constant := 11;   --  The database disk image is malformed
   SQLITE_NOTFOUND   : constant := 12;   --  Unknown opcode in sqlite3_file_control()
   SQLITE_FULL       : constant := 13;   --  Insertion failed because database is full
   SQLITE_CANTOPEN   : constant := 14;   --  Unable to open the database file
   SQLITE_PROTOCOL   : constant := 15;   --  Database lock protocol error
   SQLITE_EMPTY      : constant := 16;   --  Internal use only / no content
   SQLITE_SCHEMA     : constant := 17;   --  The database schema changed
   SQLITE_TOOBIG     : constant := 18;   --  String or BLOB exceeds size limit
   SQLITE_CONSTRAINT : constant := 19;   --  Abort due to constraint violation
   SQLITE_MISMATCH   : constant := 20;   --  Data type mismatch
   SQLITE_MISUSE     : constant := 21;   --  Library used incorrectly
   SQLITE_NOLFS      : constant := 22;   --  Uses OS features not supported on host
   SQLITE_AUTH       : constant := 23;   --  Authorization denied
   SQLITE_FORMAT     : constant := 24;   --  Not used
   SQLITE_RANGE      : constant := 25;   --  2nd parameter to sqlite3_bind out of range
   SQLITE_NOTADB     : constant := 26;   --  File opened that is not a database file
   SQLITE_NOTICE     : constant := 27;   --  Notifications from sqlite3_log()
   SQLITE_WARNING    : constant := 28;   --  Warnings from sqlite3_log()
   SQLITE_ROW        : constant := 100;  --  sqlite3_step() has another row ready
   SQLITE_DONE       : constant := 101;  --  sqlite3_step() has finished executing

   --  Fundamental SQLite column datatypes
   SQLITE_INTEGER : constant := 1;
   SQLITE_FLOAT   : constant := 2;
   SQLITE_TEXT    : constant := 3;
   SQLITE_BLOB    : constant := 4;
   SQLITE_NULL    : constant := 5;

   --  Flags for Open_V2
   SQLITE_OPEN_READONLY     : constant Interfaces.Unsigned_32 := 16#0000_0001#;
   SQLITE_OPEN_READWRITE    : constant Interfaces.Unsigned_32 := 16#0000_0002#;
   SQLITE_OPEN_CREATE       : constant Interfaces.Unsigned_32 := 16#0000_0004#;
   SQLITE_OPEN_URI          : constant Interfaces.Unsigned_32 := 16#0000_0040#;
   SQLITE_OPEN_MEMORY       : constant Interfaces.Unsigned_32 := 16#0000_0080#;
   SQLITE_OPEN_NOMUTEX      : constant Interfaces.Unsigned_32 := 16#0000_8000#;
   SQLITE_OPEN_FULLMUTEX    : constant Interfaces.Unsigned_32 := 16#0001_0000#;
   SQLITE_OPEN_SHAREDCACHE  : constant Interfaces.Unsigned_32 := 16#0002_0000#;
   SQLITE_OPEN_PRIVATECACHE : constant Interfaces.Unsigned_32 := 16#0004_0000#;
   SQLITE_OPEN_NOFOLLOW     : constant Interfaces.Unsigned_32 := 16#0100_0000#;

   --  Wrapper exceptions
   SQLITE_ERROR_E       : exception;
   SQLITE_OPEN_E        : exception;
   Finalize_Error       : exception;
   SQL_Constraint_Error : exception;

   NULL_SCHEMA_USER_VERSION : constant String := "0";

   --  Opaque C handle types
   type C_Struct is limited private;
   type Pointer_Type is access all C_Struct with Convention => C;
   type Sql_Statement is new Pointer_Type with Convention => C;
   type DB_Descriptor is new Pointer_Type with Convention => C;

   type Blob is array (Natural range <>) of aliased Interfaces.Unsigned_8;

   --  Database lifecycle
   procedure Open
     (DB             : out DB_Descriptor;
      Path           : String;
      Busy_Timeout   : Natural := 250;
      Reset_On_Error : Boolean := False);

   procedure Open_V2
     (DB           : out DB_Descriptor;
      Path         : String;
      Flags        : Interfaces.Unsigned_32;
      Busy_Timeout : Natural := 250;
      Vfs          : String := "");

   procedure Close (DB : in out DB_Descriptor);

   --  SQL execution & prepared statements
   --
   --  WARNING: Exec / Excec executes SQL directly without parameterization
   --  (including multiple semicolon-separated statements). NEVER pass
   --  unvalidated external or user-supplied strings to Exec / Excec; use
   --  Prepare + Bind instead to prevent SQL injection.
   procedure Exec (DB : DB_Descriptor; SQL : String);
   procedure Excec (DB : DB_Descriptor; SQL : String) renames Exec;

   procedure Prepare
     (DB   : DB_Descriptor;
      SQL  : String;
      Stmt : out Sql_Statement);

   function Step (Stmt : Sql_Statement) return Integer;
   function Step_Raw (Stmt : Sql_Statement) return Integer;
   procedure Reset (Stmt : Sql_Statement);
   procedure Clear_Bindings (Stmt : Sql_Statement);
   procedure Finalize (Stmt : in out Sql_Statement);

   --  Parameter binding (1-based positional and named)
   function Parameter_Index
     (Stmt           : Sql_Statement;
      Parameter_Name : String) return Positive;

   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Integer);
   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : String);
   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Interfaces.Integer_64);
   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Interfaces.IEEE_Float_64);
   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Float);
   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Boolean);
   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Unbounded_String);
   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Blob);
   procedure Bind_Null (Stmt : Sql_Statement; Column : Positive);

   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Integer);
   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : String);
   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Interfaces.Integer_64);
   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Interfaces.IEEE_Float_64);
   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Float);
   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Boolean);
   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Unbounded_String);
   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Blob);
   procedure Bind_Null (Stmt : Sql_Statement; Parameter_Name : String);

   --  Online database backup
   procedure Backup (DB : DB_Descriptor; Path : String);

   --  Column access & metadata (0-based column index)
   function Column_Count (Stmt : Sql_Statement) return Natural;
   function Column_Name (Stmt : Sql_Statement; Column : Natural) return String;
   function Column_Type (Stmt : Sql_Statement; Column : Natural) return Integer;
   function Is_Null (Stmt : Sql_Statement; Column : Natural) return Boolean;
   function Column_Bytes (Stmt : Sql_Statement; Column : Natural) return Natural;

   function Column (Stmt : Sql_Statement; Column : Natural) return Interfaces.Integer_64;
   function Column (Stmt : Sql_Statement; Column : Natural) return Interfaces.Unsigned_64;
   function Column (Stmt : Sql_Statement; Column : Natural) return Interfaces.Unsigned_32;
   function Column (Stmt : Sql_Statement; Column : Natural) return Integer;
   function Column (Stmt : Sql_Statement; Column : Natural) return Boolean;
   function Column (Stmt : Sql_Statement; Column : Natural) return Interfaces.IEEE_Float_64;
   function Column (Stmt : Sql_Statement; Column : Natural) return Float;
   function Column (Stmt : Sql_Statement; Column : Natural) return Blob;
   function Column (Stmt : Sql_Statement; Column : Natural) return String;
   function Column (Stmt : Sql_Statement; Column : Natural) return Unbounded_String;

   --  Diagnostics & metadata helpers
   function Get_Last_Sql_Error (DB : DB_Descriptor) return String;
   function Err_Code (DB : DB_Descriptor) return Integer;
   function Extended_Err_Code (DB : DB_Descriptor) return Integer;
   function Changes (DB : DB_Descriptor) return Natural;
   function Last_Insert_Rowid (DB : DB_Descriptor) return Interfaces.Integer_64;

   --  Convenience helpers
   --  WARNING: Table_Name and Where_Clause are interpolated directly into SQL;
   --  never pass unvalidated external input.
   function Get_Table_Row_Count
     (DB           : DB_Descriptor;
      Table_Name   : String;
      Where_Clause : String := "") return Natural;

   function Check_Schema_User_Version
     (DB      : DB_Descriptor;
      Pattern : String) return Boolean;

   function Get_Schema_User_Version (DB : DB_Descriptor) return String;

   --  WARNING: Table_Name is interpolated directly into SQL; never pass
   --  unvalidated external input.
   procedure Clear_Table (DB : DB_Descriptor; Table_Name : String);

   --  Library info
   function Threadsafe return Integer;
   function Lib_Version return String;
   function Lib_Version_Number return Integer;

private

   type C_Struct is limited record
      Dummy : Interfaces.C.char;
   end record with Convention => C;

end Sqlite3_Interface;
