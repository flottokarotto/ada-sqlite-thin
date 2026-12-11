--------------------------------------------------------------------------------
--  Raw C API bindings matching vendor/sqlite-amalgamation-3550000/sqlite3.h
--  SPDX-License-Identifier: 0BSD
--------------------------------------------------------------------------------

with Interfaces;
with Interfaces.C;
with Interfaces.C.Strings;
with System;
with System.Storage_Elements;

package Sqlite3_Interface.Raw is

   SQLITE_STATIC : constant System.Address := System.Null_Address;
   SQLITE_TRANSIENT : constant System.Address :=
     System.Storage_Elements.To_Address
       (System.Storage_Elements.Integer_Address'Last);

   type Backup_Struct is limited record
      Dummy : Interfaces.C.char;
   end record with Convention => C;

   type Backup_Handle is access all Backup_Struct with Convention => C;

   --  Library info
   function sqlite3_libversion return Interfaces.C.Strings.chars_ptr
     with Import, Convention => C, External_Name => "sqlite3_libversion";

   function sqlite3_libversion_number return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_libversion_number";

   function sqlite3_sourceid return Interfaces.C.Strings.chars_ptr
     with Import, Convention => C, External_Name => "sqlite3_sourceid";

   function sqlite3_threadsafe return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_threadsafe";

   --  Database connection lifecycle
   function sqlite3_open
     (Filename : Interfaces.C.char_array;
      DB       : out DB_Descriptor) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_open";

   function sqlite3_open_v2
     (Filename : Interfaces.C.char_array;
      DB       : out DB_Descriptor;
      Flags    : Interfaces.C.int;
      Vfs      : System.Address) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_open_v2";

   function sqlite3_close (DB : DB_Descriptor) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_close";

   function sqlite3_close_v2 (DB : DB_Descriptor) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_close_v2";

   function sqlite3_busy_timeout
     (DB : DB_Descriptor;
      MS : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_busy_timeout";

   --  SQL execution & prepared statements
   function sqlite3_exec
     (DB       : DB_Descriptor;
      SQL      : Interfaces.C.char_array;
      Callback : System.Address;
      Arg      : System.Address;
      Err_Msg  : System.Address) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_exec";

   function sqlite3_prepare_v2
     (DB     : DB_Descriptor;
      SQL    : Interfaces.C.char_array;
      N_Byte : Interfaces.C.int;
      Stmt   : out Sql_Statement;
      Tail   : System.Address) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_prepare_v2";

   function sqlite3_step (Stmt : Sql_Statement) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_step";

   function sqlite3_reset (Stmt : Sql_Statement) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_reset";

   function sqlite3_clear_bindings (Stmt : Sql_Statement) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_clear_bindings";

   function sqlite3_finalize (Stmt : Sql_Statement) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_finalize";

   --  Parameter binding
   function sqlite3_bind_parameter_index
     (Stmt : Sql_Statement;
      Name : Interfaces.C.char_array) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_bind_parameter_index";

   function sqlite3_bind_parameter_count
     (Stmt : Sql_Statement) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_bind_parameter_count";

   function sqlite3_bind_int
     (Stmt  : Sql_Statement;
      Index : Interfaces.C.int;
      Val   : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_bind_int";

   function sqlite3_bind_int64
     (Stmt  : Sql_Statement;
      Index : Interfaces.C.int;
      Val   : Interfaces.Integer_64) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_bind_int64";

   function sqlite3_bind_double
     (Stmt  : Sql_Statement;
      Index : Interfaces.C.int;
      Val   : Interfaces.IEEE_Float_64) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_bind_double";

   function sqlite3_bind_text
     (Stmt       : Sql_Statement;
      Index      : Interfaces.C.int;
      Val        : System.Address;
      N_Bytes    : Interfaces.C.int;
      Destructor : System.Address) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_bind_text";

   function sqlite3_bind_blob
     (Stmt       : Sql_Statement;
      Index      : Interfaces.C.int;
      Val        : System.Address;
      N_Bytes    : Interfaces.C.int;
      Destructor : System.Address) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_bind_blob";

   function sqlite3_bind_null
     (Stmt  : Sql_Statement;
      Index : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_bind_null";

   --  Column access & metadata
   function sqlite3_column_count (Stmt : Sql_Statement) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_column_count";

   function sqlite3_column_name
     (Stmt : Sql_Statement;
      Col  : Interfaces.C.int) return Interfaces.C.Strings.chars_ptr
     with Import, Convention => C, External_Name => "sqlite3_column_name";

   function sqlite3_column_type
     (Stmt : Sql_Statement;
      Col  : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_column_type";

   function sqlite3_column_bytes
     (Stmt : Sql_Statement;
      Col  : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_column_bytes";

   function sqlite3_column_int
     (Stmt : Sql_Statement;
      Col  : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_column_int";

   function sqlite3_column_int64
     (Stmt : Sql_Statement;
      Col  : Interfaces.C.int) return Interfaces.Integer_64
     with Import, Convention => C, External_Name => "sqlite3_column_int64";

   function sqlite3_column_double
     (Stmt : Sql_Statement;
      Col  : Interfaces.C.int) return Interfaces.IEEE_Float_64
     with Import, Convention => C, External_Name => "sqlite3_column_double";

   function sqlite3_column_text
     (Stmt : Sql_Statement;
      Col  : Interfaces.C.int) return System.Address
     with Import, Convention => C, External_Name => "sqlite3_column_text";

   function sqlite3_column_blob
     (Stmt : Sql_Statement;
      Col  : Interfaces.C.int) return System.Address
     with Import, Convention => C, External_Name => "sqlite3_column_blob";

   --  Error & connection state
   function sqlite3_errmsg (DB : DB_Descriptor) return Interfaces.C.Strings.chars_ptr
     with Import, Convention => C, External_Name => "sqlite3_errmsg";

   function sqlite3_errcode (DB : DB_Descriptor) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_errcode";

   function sqlite3_extended_errcode (DB : DB_Descriptor) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_extended_errcode";

   function sqlite3_errstr (Err : Interfaces.C.int) return Interfaces.C.Strings.chars_ptr
     with Import, Convention => C, External_Name => "sqlite3_errstr";

   function sqlite3_db_handle (Stmt : Sql_Statement) return DB_Descriptor
     with Import, Convention => C, External_Name => "sqlite3_db_handle";

   function sqlite3_changes (DB : DB_Descriptor) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_changes";

   function sqlite3_last_insert_rowid (DB : DB_Descriptor) return Interfaces.Integer_64
     with Import, Convention => C, External_Name => "sqlite3_last_insert_rowid";

   --  Online backup API
   function sqlite3_backup_init
     (Dest        : DB_Descriptor;
      Dest_Name   : Interfaces.C.char_array;
      Source      : DB_Descriptor;
      Source_Name : Interfaces.C.char_array) return Backup_Handle
     with Import, Convention => C, External_Name => "sqlite3_backup_init";

   function sqlite3_backup_step
     (Backup : Backup_Handle;
      Pages  : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_backup_step";

   function sqlite3_backup_finish (Backup : Backup_Handle) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_backup_finish";

   function sqlite3_backup_remaining (Backup : Backup_Handle) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_backup_remaining";

   function sqlite3_backup_pagecount (Backup : Backup_Handle) return Interfaces.C.int
     with Import, Convention => C, External_Name => "sqlite3_backup_pagecount";

end Sqlite3_Interface.Raw;
