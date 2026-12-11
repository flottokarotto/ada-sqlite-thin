--------------------------------------------------------------------------------
--  Thin Ada wrapper for SQLite3 (vendored amalgamation)
--  SPDX-License-Identifier: 0BSD
--------------------------------------------------------------------------------

with Ada.Directories;
with Ada.Exceptions;
with Interfaces.C.Strings;
with Sqlite3_Interface.Raw;
with System;

package body Sqlite3_Interface is

   use type Interfaces.C.int;
   use type Interfaces.C.Strings.chars_ptr;
   use type Sqlite3_Interface.Raw.Backup_Handle;
   use type System.Address;

   function Primary_Code (Status : Interfaces.C.int) return Integer is
   begin
      return Integer (Status) mod 256;
   end Primary_Code;

   function Error_Message
     (Status : Interfaces.C.int;
      DB     : DB_Descriptor := null) return String
   is
      Err_Str_Ptr : constant Interfaces.C.Strings.chars_ptr :=
        Raw.sqlite3_errstr (Status);
   begin
      if DB /= null then
         declare
            Msg : constant String := Get_Last_Sql_Error (DB);
         begin
            if Msg'Length > 0 then
               return Msg;
            end if;
         end;
      end if;

      if Err_Str_Ptr /= Interfaces.C.Strings.Null_Ptr then
         return Interfaces.C.Strings.Value (Err_Str_Ptr);
      end if;

      return "SQLite error" & Interfaces.C.int'Image (Status);
   end Error_Message;

   procedure Raise_On_Error
     (Status  : Interfaces.C.int;
      DB      : DB_Descriptor := null;
      Context : String := "")
   is
      Code : constant Integer := Primary_Code (Status);
      Msg  : constant String := Error_Message (Status, DB);
      Prefix : constant String :=
        (if Context'Length > 0 then Context & ": " else "");
   begin
      if Code = SQLITE_OK or else Code = SQLITE_ROW or else Code = SQLITE_DONE then
         return;
      elsif Code = SQLITE_CONSTRAINT then
         raise SQL_Constraint_Error with Prefix & Msg;
      elsif Code = SQLITE_CORRUPT then
         raise SQLITE_ERROR_E with Prefix & "DB CORRUPT (SQLITE_CORRUPT): " & Msg;
      elsif Code = SQLITE_NOTADB then
         raise SQLITE_ERROR_E with Prefix & "DB CORRUPT (SQLITE_NOTADB): " & Msg;
      elsif Code = SQLITE_FORMAT then
         raise SQLITE_ERROR_E with Prefix & "DB CORRUPT (SQLITE_FORMAT): " & Msg;
      elsif Code = SQLITE_IOERR then
         raise SQLITE_ERROR_E with Prefix & "DB I/O ERROR (SQLITE_IOERR): " & Msg;
      else
         raise SQLITE_ERROR_E
           with Prefix & Msg & " (Status:" & Interfaces.C.int'Image (Status) & ")";
      end if;
   end Raise_On_Error;

   procedure Close_Quietly (DB : in out DB_Descriptor) is
      Dummy : Interfaces.C.int;
      pragma Unreferenced (Dummy);
   begin
      if DB /= null then
         Dummy := Raw.sqlite3_close_v2 (DB);
         DB := null;
      end if;
   end Close_Quietly;

   procedure Require_DB (DB : DB_Descriptor) is
   begin
      if DB = null then
         raise SQLITE_ERROR_E with "Database handle is null";
      end if;
   end Require_DB;

   procedure Require_Stmt (Stmt : Sql_Statement) is
   begin
      if Stmt = null then
         raise SQLITE_ERROR_E with "Statement handle is null";
      end if;
   end Require_Stmt;

   function Is_Corruption_Code (Status : Interfaces.C.int) return Boolean is
      Code : constant Integer := Primary_Code (Status);
   begin
      return Code = SQLITE_CORRUPT or else Code = SQLITE_NOTADB;
   end Is_Corruption_Code;

   function Quarantine_Slot_Free (Candidate : String) return Boolean is
   begin
      return not Ada.Directories.Exists (Candidate)
        and then not Ada.Directories.Exists (Candidate & "-wal")
        and then not Ada.Directories.Exists (Candidate & "-shm")
        and then not Ada.Directories.Exists (Candidate & "-journal");
   end Quarantine_Slot_Free;

   function Next_Quarantine_Path (Path : String) return String is
      Base : constant String := Path & ".corrupt";
   begin
      if Quarantine_Slot_Free (Base) then
         return Base;
      end if;

      for I in 1 .. 1000 loop
         declare
            Img       : constant String := Positive'Image (I);
            Candidate : constant String :=
              Base & "." & Img (Img'First + 1 .. Img'Last);
         begin
            if Quarantine_Slot_Free (Candidate) then
               return Candidate;
            end if;
         end;
      end loop;

      raise SQLITE_OPEN_E with "No free quarantine filename for " & Path;
   end Next_Quarantine_Path;

   procedure Rename_If_Exists (Old_Name, New_Name : String) is
   begin
      if Ada.Directories.Exists (Old_Name) then
         Ada.Directories.Rename (Old_Name => Old_Name, New_Name => New_Name);
      end if;
   end Rename_If_Exists;

   procedure Quarantine_Database (Path : String) is
      Target : constant String := Next_Quarantine_Path (Path);
   begin
      Rename_If_Exists (Path, Target);
      Rename_If_Exists (Path & "-wal", Target & "-wal");
      Rename_If_Exists (Path & "-shm", Target & "-shm");
      Rename_If_Exists (Path & "-journal", Target & "-journal");
   exception
      when SQLITE_OPEN_E =>
         raise;
      when Err : others =>
         raise SQLITE_OPEN_E
           with "Failed to quarantine corrupt database '" & Path & "': " &
           Ada.Exceptions.Exception_Message (Err);
   end Quarantine_Database;

   procedure Set_Busy_Timeout_Or_Raise
     (DB           : in out DB_Descriptor;
      Busy_Timeout : Natural)
   is
      Status : Interfaces.C.int;
   begin
      Status := Raw.sqlite3_busy_timeout (DB, Interfaces.C.int (Busy_Timeout));
      if Status /= SQLITE_OK then
         declare
            Msg : constant String := Error_Message (Status, DB);
         begin
            Close_Quietly (DB);
            raise SQLITE_OPEN_E with "sqlite3_busy_timeout failed: " & Msg;
         end;
     end if;
   end Set_Busy_Timeout_Or_Raise;

   --  Database lifecycle

   procedure Open
     (DB             : out DB_Descriptor;
      Path           : String;
      Busy_Timeout   : Natural := 250;
      Reset_On_Error : Boolean := False)
   is
      C_Path : constant Interfaces.C.char_array := Interfaces.C.To_C (Path);
      Can_Reset : constant Boolean :=
        Reset_On_Error and then Path /= ":memory:" and then Path /= "";
      Status : Interfaces.C.int;

      procedure Quarantine_And_Reopen is
      begin
         Close_Quietly (DB);
         Quarantine_Database (Path);
         Status := Raw.sqlite3_open (Filename => C_Path, DB => DB);
         if Status /= SQLITE_OK then
            declare
               Retry_Err : constant String := Error_Message (Status, DB);
            begin
               Close_Quietly (DB);
               raise SQLITE_OPEN_E with Retry_Err;
            end;
         end if;
         Set_Busy_Timeout_Or_Raise (DB, Busy_Timeout);
      end Quarantine_And_Reopen;
   begin
      DB := null;
      Status := Raw.sqlite3_open (Filename => C_Path, DB => DB);

      if Status /= SQLITE_OK then
         if Can_Reset and then Is_Corruption_Code (Status) then
            Quarantine_And_Reopen;
            return;
         else
            declare
               First_Err : constant String := Error_Message (Status, DB);
            begin
               Close_Quietly (DB);
               raise SQLITE_OPEN_E with First_Err;
            end;
         end if;
      end if;

      Set_Busy_Timeout_Or_Raise (DB, Busy_Timeout);

      --  SQLite opens lazily; probe schema readability when Reset_On_Error is enabled
      --  so SQLITE_NOTADB/SQLITE_CORRUPT are detected immediately.
      if Can_Reset then
         Status := Raw.sqlite3_exec
           (DB       => DB,
            SQL      => Interfaces.C.To_C ("PRAGMA schema_version;"),
            Callback => System.Null_Address,
            Arg      => System.Null_Address,
            Err_Msg  => System.Null_Address);

         if Status /= SQLITE_OK then
            if Is_Corruption_Code (Status) then
               Quarantine_And_Reopen;
            else
               declare
                  Probe_Err : constant String := Error_Message (Status, DB);
               begin
                  Close_Quietly (DB);
                  raise SQLITE_OPEN_E with Probe_Err;
               end;
            end if;
         end if;
      end if;
   end Open;

   procedure Open_V2
     (DB           : out DB_Descriptor;
      Path         : String;
      Flags        : Interfaces.Unsigned_32;
      Busy_Timeout : Natural := 250;
      Vfs          : String := "")
   is
      C_Path : constant Interfaces.C.char_array := Interfaces.C.To_C (Path);
      C_Vfs  : aliased constant Interfaces.C.char_array := Interfaces.C.To_C (Vfs);
      Vfs_Addr : constant System.Address :=
        (if Vfs'Length = 0 then System.Null_Address
         else C_Vfs (C_Vfs'First)'Address);
      Status : Interfaces.C.int;
   begin
      DB := null;
      Status := Raw.sqlite3_open_v2
        (Filename => C_Path,
         DB       => DB,
         Flags    => Interfaces.C.int (Flags),
         Vfs      => Vfs_Addr);

      if Status /= SQLITE_OK then
         declare
            Msg : constant String := Error_Message (Status, DB);
         begin
            Close_Quietly (DB);
            raise SQLITE_OPEN_E with Msg;
         end;
      end if;

      Status := Raw.sqlite3_busy_timeout (DB, Interfaces.C.int (Busy_Timeout));
      if Status /= SQLITE_OK then
         declare
            Msg : constant String := Error_Message (Status, DB);
         begin
            Close_Quietly (DB);
            raise SQLITE_OPEN_E with "sqlite3_busy_timeout failed: " & Msg;
         end;
      end if;
   end Open_V2;

   procedure Close (DB : in out DB_Descriptor) is
      Status : Interfaces.C.int;
   begin
      if DB = null then
         return;
      end if;

      Status := Raw.sqlite3_close_v2 (DB);
      if Status /= SQLITE_OK then
         Raise_On_Error (Status, DB, "Close");
      end if;
      DB := null;
   end Close;

   --  SQL execution & prepared statements

   procedure Exec (DB : DB_Descriptor; SQL : String) is
      C_SQL  : constant Interfaces.C.char_array := Interfaces.C.To_C (SQL);
      Status : Interfaces.C.int;
   begin
      Require_DB (DB);
      Status := Raw.sqlite3_exec
        (DB       => DB,
         SQL      => C_SQL,
         Callback => System.Null_Address,
         Arg      => System.Null_Address,
         Err_Msg  => System.Null_Address);

      if Status /= SQLITE_OK then
         Raise_On_Error (Status, DB, "SQL: " & SQL);
      end if;
   end Exec;

   procedure Prepare
     (DB   : DB_Descriptor;
      SQL  : String;
      Stmt : out Sql_Statement)
   is
      C_SQL  : constant Interfaces.C.char_array := Interfaces.C.To_C (SQL);
      Status : Interfaces.C.int;
   begin
      Stmt := null;
      Require_DB (DB);

      Status := Raw.sqlite3_prepare_v2
        (DB     => DB,
         SQL    => C_SQL,
         N_Byte => -1,
         Stmt   => Stmt,
         Tail   => System.Null_Address);

      if Status /= SQLITE_OK then
         Stmt := null;
         Raise_On_Error (Status, DB, "Prepare");
      end if;
   end Prepare;

   function Step (Stmt : Sql_Statement) return Integer is
      Result : Interfaces.C.int;
      Code   : Integer;
   begin
      Require_Stmt (Stmt);
      Result := Raw.sqlite3_step (Stmt);
      Code := Primary_Code (Result);

      if Code = SQLITE_ROW or else Code = SQLITE_DONE then
         return Code;
      end if;

      Raise_On_Error (Result, Raw.sqlite3_db_handle (Stmt), "Step");
      return Code;
   end Step;

   function Step_Raw (Stmt : Sql_Statement) return Integer is
   begin
      Require_Stmt (Stmt);
      return Integer (Raw.sqlite3_step (Stmt));
   end Step_Raw;

   procedure Reset (Stmt : Sql_Statement) is
      Status : Interfaces.C.int;
   begin
      if Stmt = null then
         return;
      end if;

      Status := Raw.sqlite3_reset (Stmt);
      --  sqlite3_reset repeats the error code of the most recent failed Step.
      --  Only SQLITE_MISUSE indicates an invalid Reset call itself.
      if Primary_Code (Status) = SQLITE_MISUSE then
         Raise_On_Error (Status, Raw.sqlite3_db_handle (Stmt), "Reset");
      end if;
   end Reset;

   procedure Clear_Bindings (Stmt : Sql_Statement) is
      Status : Interfaces.C.int;
   begin
      Require_Stmt (Stmt);
      Status := Raw.sqlite3_clear_bindings (Stmt);
      if Status /= SQLITE_OK then
         Raise_On_Error (Status, Raw.sqlite3_db_handle (Stmt), "Clear_Bindings");
      end if;
   end Clear_Bindings;

   procedure Finalize (Stmt : in out Sql_Statement) is
      Status : Interfaces.C.int;
   begin
      if Stmt = null then
         return;
      end if;

      Status := Raw.sqlite3_finalize (Stmt);
      Stmt := null;

      if Primary_Code (Status) = SQLITE_MISUSE then
         raise Finalize_Error with "sqlite3_finalize returned SQLITE_MISUSE";
      end if;
   end Finalize;

   --  Parameter binding

   function Parameter_Index
     (Stmt           : Sql_Statement;
      Parameter_Name : String) return Positive
   is
      Index : Interfaces.C.int;
   begin
      Require_Stmt (Stmt);
      if Parameter_Name'Length = 0 then
         raise SQLITE_ERROR_E with "Parameter_Name must not be empty";
      end if;

      declare
         First : constant Character := Parameter_Name (Parameter_Name'First);
         Normalized : constant String :=
           (if First = ':' or else First = '@' or else First = '$' or else First = '?'
            then Parameter_Name
            else ":" & Parameter_Name);
         C_Name : constant Interfaces.C.char_array := Interfaces.C.To_C (Normalized);
      begin
         Index := Raw.sqlite3_bind_parameter_index (Stmt, C_Name);
         if Index <= 0 then
            raise SQLITE_ERROR_E with "Unknown SQL parameter: " & Normalized;
         end if;
         return Positive (Index);
      end;
   end Parameter_Index;

   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Integer) is
      Status : Interfaces.C.int;
   begin
      Require_Stmt (Stmt);
      Status := Raw.sqlite3_bind_int
        (Stmt  => Stmt,
         Index => Interfaces.C.int (Column),
         Val   => Interfaces.C.int (Val));
      if Status /= SQLITE_OK then
         Raise_On_Error (Status, Raw.sqlite3_db_handle (Stmt), "Bind Integer");
      end if;
   end Bind;

   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Boolean) is
   begin
      Bind (Stmt, Column, (if Val then Integer'(1) else Integer'(0)));
   end Bind;

   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : String) is
      Status     : Interfaces.C.int;
      Empty_Byte : aliased Interfaces.C.char := Interfaces.C.nul;
   begin
      Require_Stmt (Stmt);

      if Val'Length = 0 then
         Status := Raw.sqlite3_bind_text
           (Stmt       => Stmt,
            Index      => Interfaces.C.int (Column),
            Val        => Empty_Byte'Address,
            N_Bytes    => 0,
            Destructor => Raw.SQLITE_STATIC);
      else
         if Val'Length > Natural (Interfaces.C.int'Last) then
            raise SQLITE_ERROR_E with "String exceeds SQLite bind length limit";
         end if;

         Status := Raw.sqlite3_bind_text
           (Stmt       => Stmt,
            Index      => Interfaces.C.int (Column),
            Val        => Val (Val'First)'Address,
            N_Bytes    => Interfaces.C.int (Val'Length),
            Destructor => Raw.SQLITE_TRANSIENT);
      end if;

      if Status /= SQLITE_OK then
         Raise_On_Error (Status, Raw.sqlite3_db_handle (Stmt), "Bind String");
      end if;
   end Bind;

   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Unbounded_String) is
   begin
      Bind (Stmt, Column, To_String (Val));
   end Bind;

   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Blob) is
      Status     : Interfaces.C.int;
      Empty_Byte : aliased Interfaces.Unsigned_8 := 0;
   begin
      Require_Stmt (Stmt);

      if Val'Length = 0 then
         Status := Raw.sqlite3_bind_blob
           (Stmt       => Stmt,
            Index      => Interfaces.C.int (Column),
            Val        => Empty_Byte'Address,
            N_Bytes    => 0,
            Destructor => Raw.SQLITE_STATIC);
      else
         if Val'Length > Natural (Interfaces.C.int'Last) then
            raise SQLITE_ERROR_E with "Blob exceeds SQLite bind length limit";
         end if;

         Status := Raw.sqlite3_bind_blob
           (Stmt       => Stmt,
            Index      => Interfaces.C.int (Column),
            Val        => Val (Val'First)'Address,
            N_Bytes    => Interfaces.C.int (Val'Length),
            Destructor => Raw.SQLITE_TRANSIENT);
      end if;

      if Status /= SQLITE_OK then
         Raise_On_Error (Status, Raw.sqlite3_db_handle (Stmt), "Bind Blob");
      end if;
   end Bind;

   procedure Bind (Stmt : Sql_Statement; Column : Positive; Val : Float) is
   begin
      Bind (Stmt, Column, Interfaces.IEEE_Float_64 (Val));
   end Bind;

   procedure Bind
     (Stmt   : Sql_Statement;
      Column : Positive;
      Val    : Interfaces.Integer_64)
   is
      Status : Interfaces.C.int;
   begin
      Require_Stmt (Stmt);
      Status := Raw.sqlite3_bind_int64
        (Stmt  => Stmt,
         Index => Interfaces.C.int (Column),
         Val   => Val);
      if Status /= SQLITE_OK then
         Raise_On_Error (Status, Raw.sqlite3_db_handle (Stmt), "Bind Integer_64");
      end if;
   end Bind;

   procedure Bind
     (Stmt   : Sql_Statement;
      Column : Positive;
      Val    : Interfaces.IEEE_Float_64)
   is
      Status : Interfaces.C.int;
   begin
      Require_Stmt (Stmt);
      Status := Raw.sqlite3_bind_double
        (Stmt  => Stmt,
         Index => Interfaces.C.int (Column),
         Val   => Val);
      if Status /= SQLITE_OK then
         Raise_On_Error (Status, Raw.sqlite3_db_handle (Stmt), "Bind IEEE_Float_64");
      end if;
   end Bind;

   procedure Bind_Null (Stmt : Sql_Statement; Column : Positive) is
      Status : Interfaces.C.int;
   begin
      Require_Stmt (Stmt);
      Status := Raw.sqlite3_bind_null (Stmt, Interfaces.C.int (Column));
      if Status /= SQLITE_OK then
         Raise_On_Error (Status, Raw.sqlite3_db_handle (Stmt), "Bind_Null");
      end if;
   end Bind_Null;

   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Integer) is
   begin
      Bind (Stmt, Parameter_Index (Stmt, Parameter_Name), Val);
   end Bind;

   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : String) is
   begin
      Bind (Stmt, Parameter_Index (Stmt, Parameter_Name), Val);
   end Bind;

   procedure Bind
     (Stmt           : Sql_Statement;
      Parameter_Name : String;
      Val            : Interfaces.Integer_64) is
   begin
      Bind (Stmt, Parameter_Index (Stmt, Parameter_Name), Val);
   end Bind;

   procedure Bind
     (Stmt           : Sql_Statement;
      Parameter_Name : String;
      Val            : Interfaces.IEEE_Float_64) is
   begin
      Bind (Stmt, Parameter_Index (Stmt, Parameter_Name), Val);
   end Bind;

   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Float) is
   begin
      Bind (Stmt, Parameter_Index (Stmt, Parameter_Name), Val);
   end Bind;

   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Boolean) is
   begin
      Bind (Stmt, Parameter_Index (Stmt, Parameter_Name), Val);
   end Bind;

   procedure Bind
     (Stmt           : Sql_Statement;
      Parameter_Name : String;
      Val            : Unbounded_String) is
   begin
      Bind (Stmt, Parameter_Index (Stmt, Parameter_Name), Val);
   end Bind;

   procedure Bind (Stmt : Sql_Statement; Parameter_Name : String; Val : Blob) is
   begin
      Bind (Stmt, Parameter_Index (Stmt, Parameter_Name), Val);
   end Bind;

   procedure Bind_Null (Stmt : Sql_Statement; Parameter_Name : String) is
   begin
      Bind_Null (Stmt, Parameter_Index (Stmt, Parameter_Name));
   end Bind_Null;

   --  Online backup

   procedure Backup (DB : DB_Descriptor; Path : String) is
      C_Path   : constant Interfaces.C.char_array := Interfaces.C.To_C (Path);
      C_Main   : constant Interfaces.C.char_array := Interfaces.C.To_C ("main");
      Dest     : DB_Descriptor := null;
      Handle   : Raw.Backup_Handle := null;
      Status   : Interfaces.C.int;
      Finish   : Interfaces.C.int;
      Retries  : Natural := 0;
      Max_Busy_Retries : constant Natural := 500;
   begin
      Require_DB (DB);

      Status := Raw.sqlite3_open (Filename => C_Path, DB => Dest);
      if Status /= SQLITE_OK then
         declare
            Msg : constant String := Error_Message (Status, Dest);
         begin
            Close_Quietly (Dest);
            raise SQLITE_ERROR_E with "Backup open failed: " & Msg;
         end;
      end if;

      Handle := Raw.sqlite3_backup_init
        (Dest        => Dest,
         Dest_Name   => C_Main,
         Source      => DB,
         Source_Name => C_Main);

      if Handle = null then
         declare
            Msg : constant String := Get_Last_Sql_Error (Dest);
         begin
            Close_Quietly (Dest);
            raise SQLITE_ERROR_E with "Backup init failed: " & Msg;
         end;
      end if;

      loop
         Status := Raw.sqlite3_backup_step (Handle, -1);
         exit when Status /= SQLITE_BUSY and then Status /= SQLITE_LOCKED;
         exit when Retries >= Max_Busy_Retries;
         Retries := Retries + 1;
         delay 0.01;
      end loop;

      Finish := Raw.sqlite3_backup_finish (Handle);
      Handle := null;

      if Status /= SQLITE_DONE then
         declare
            Msg : constant String := Error_Message (Status, Dest);
         begin
            Close_Quietly (Dest);
            raise SQLITE_ERROR_E with "Backup step failed: " & Msg;
         end;
      end if;

      if Finish /= SQLITE_OK then
         declare
            Msg : constant String := Error_Message (Finish, Dest);
         begin
            Close_Quietly (Dest);
            raise SQLITE_ERROR_E with "Backup finish failed: " & Msg;
         end;
      end if;

      Close_Quietly (Dest);
   exception
      when others =>
         if Handle /= null then
            Finish := Raw.sqlite3_backup_finish (Handle);
         end if;
         Close_Quietly (Dest);
         raise;
   end Backup;

   --  Column access & metadata

   function Column_Count (Stmt : Sql_Statement) return Natural is
      Count : Interfaces.C.int;
   begin
      Require_Stmt (Stmt);
      Count := Raw.sqlite3_column_count (Stmt);
      return (if Count > 0 then Natural (Count) else 0);
   end Column_Count;

   function Column_Name (Stmt : Sql_Statement; Column : Natural) return String is
      Ptr : Interfaces.C.Strings.chars_ptr;
   begin
      Require_Stmt (Stmt);
      Ptr := Raw.sqlite3_column_name (Stmt, Interfaces.C.int (Column));
      if Ptr = Interfaces.C.Strings.Null_Ptr then
         return "";
      end if;
      return Interfaces.C.Strings.Value (Ptr);
   end Column_Name;

   function Column_Type (Stmt : Sql_Statement; Column : Natural) return Integer is
   begin
      Require_Stmt (Stmt);
      return Integer (Raw.sqlite3_column_type (Stmt, Interfaces.C.int (Column)));
   end Column_Type;

   function Is_Null (Stmt : Sql_Statement; Column : Natural) return Boolean is
   begin
      return Column_Type (Stmt, Column) = SQLITE_NULL;
   end Is_Null;

   function Column_Bytes (Stmt : Sql_Statement; Column : Natural) return Natural is
      Tmp : Interfaces.C.int;
   begin
      Require_Stmt (Stmt);
      Tmp := Raw.sqlite3_column_bytes (Stmt, Interfaces.C.int (Column));
      if Tmp < 0 then
         raise SQLITE_ERROR_E with "sqlite3_column_bytes returned negative count";
      end if;
      return Natural (Tmp);
   end Column_Bytes;

   function Column (Stmt : Sql_Statement; Column : Natural) return Interfaces.Integer_64 is
   begin
      Require_Stmt (Stmt);
      return Raw.sqlite3_column_int64 (Stmt, Interfaces.C.int (Column));
   end Column;

   function Column (Stmt : Sql_Statement; Column : Natural) return Interfaces.Unsigned_64 is
      Tmp : constant Interfaces.Integer_64 := Sqlite3_Interface.Column (Stmt, Column);
   begin
      return Interfaces.Unsigned_64 (Tmp);
   end Column;

   function Column (Stmt : Sql_Statement; Column : Natural) return Integer is
   begin
      Require_Stmt (Stmt);
      return Integer (Raw.sqlite3_column_int (Stmt, Interfaces.C.int (Column)));
   end Column;

   function Column (Stmt : Sql_Statement; Column : Natural) return Interfaces.Unsigned_32 is
      Tmp : constant Interfaces.Integer_64 := Sqlite3_Interface.Column (Stmt, Column);
   begin
      return Interfaces.Unsigned_32 (Tmp);
   end Column;

   function Column (Stmt : Sql_Statement; Column : Natural) return Interfaces.IEEE_Float_64 is
   begin
      Require_Stmt (Stmt);
      return Raw.sqlite3_column_double (Stmt, Interfaces.C.int (Column));
   end Column;

   function Column (Stmt : Sql_Statement; Column : Natural) return Float is
      Result : constant Interfaces.IEEE_Float_64 :=
        Sqlite3_Interface.Column (Stmt, Column);
   begin
      return Float (Result);
   end Column;

   function Column (Stmt : Sql_Statement; Column : Natural) return Boolean is
      Tmp : constant Integer := Sqlite3_Interface.Column (Stmt, Column);
   begin
      case Tmp is
         when 0 => return False;
         when 1 => return True;
         when others => raise Constraint_Error;
      end case;
   end Column;

   function Column (Stmt : Sql_Statement; Column : Natural) return Blob is
      Ptr    : System.Address;
      NBytes : Interfaces.C.int;
      Empty  : constant Blob (1 .. 0) := (others => 0);
   begin
      Require_Stmt (Stmt);
      --  Call sqlite3_column_blob BEFORE sqlite3_column_bytes so any type
      --  conversion completes before the byte count is queried.
      Ptr := Raw.sqlite3_column_blob (Stmt, Interfaces.C.int (Column));
      if Ptr = System.Null_Address then
         return Empty;
      end if;

      NBytes := Raw.sqlite3_column_bytes (Stmt, Interfaces.C.int (Column));
      if NBytes <= 0 then
         return Empty;
      end if;

      declare
         subtype Overlay_Blob is Blob (1 .. Natural (NBytes));
         View : Overlay_Blob with Import, Address => Ptr;
         Result : constant Overlay_Blob := View;
      begin
         return Result;
      end;
   end Column;

   function Column (Stmt : Sql_Statement; Column : Natural) return String is
      Ptr    : System.Address;
      NBytes : Interfaces.C.int;
   begin
      Require_Stmt (Stmt);
      --  Call sqlite3_column_text BEFORE sqlite3_column_bytes.
      Ptr := Raw.sqlite3_column_text (Stmt, Interfaces.C.int (Column));
      if Ptr = System.Null_Address then
         return "";
      end if;

      NBytes := Raw.sqlite3_column_bytes (Stmt, Interfaces.C.int (Column));
      if NBytes <= 0 then
         return "";
      end if;

      declare
         subtype Overlay_String is String (1 .. Natural (NBytes));
         View : Overlay_String with Import, Address => Ptr;
         Result : constant Overlay_String := View;
      begin
         return Result;
      end;
   end Column;

   function Column (Stmt : Sql_Statement; Column : Natural) return Unbounded_String is
      Result : constant String := Sqlite3_Interface.Column (Stmt, Column);
   begin
      return To_Unbounded_String (Result);
   end Column;

   --  Diagnostics & metadata helpers

   function Get_Last_Sql_Error (DB : DB_Descriptor) return String is
      Tmp : Interfaces.C.Strings.chars_ptr;
   begin
      if DB = null then
         return "";
      end if;

      Tmp := Raw.sqlite3_errmsg (DB);
      if Tmp = Interfaces.C.Strings.Null_Ptr then
         return "";
      end if;

      return Interfaces.C.Strings.Value (Tmp);
   end Get_Last_Sql_Error;

   function Err_Code (DB : DB_Descriptor) return Integer is
   begin
      Require_DB (DB);
      return Integer (Raw.sqlite3_errcode (DB));
   end Err_Code;

   function Extended_Err_Code (DB : DB_Descriptor) return Integer is
   begin
      Require_DB (DB);
      return Integer (Raw.sqlite3_extended_errcode (DB));
   end Extended_Err_Code;

   function Changes (DB : DB_Descriptor) return Natural is
      Count : Interfaces.C.int;
   begin
      Require_DB (DB);
      Count := Raw.sqlite3_changes (DB);
      return (if Count > 0 then Natural (Count) else 0);
   end Changes;

   function Last_Insert_Rowid (DB : DB_Descriptor) return Interfaces.Integer_64 is
   begin
      Require_DB (DB);
      return Raw.sqlite3_last_insert_rowid (DB);
   end Last_Insert_Rowid;

   --  Convenience helpers

   function Get_Table_Row_Count
     (DB           : DB_Descriptor;
      Table_Name   : String;
      Where_Clause : String := "") return Natural
   is
      SQL : constant String :=
        "SELECT COUNT(*) FROM " & Table_Name &
        (if Where_Clause'Length > 0 then " " & Where_Clause else "") & ";";
      Stmt   : Sql_Statement := null;
      Status : Integer;
      Result : Natural;
   begin
      Prepare (DB => DB, SQL => SQL, Stmt => Stmt);
      Status := Step (Stmt);
      if Status /= SQLITE_ROW then
         Finalize (Stmt);
         raise SQLITE_ERROR_E with "Get_Table_Row_Count did not return a row";
      end if;

      Result := Column (Stmt => Stmt, Column => 0);
      Finalize (Stmt);
      return Result;
   exception
      when Error : others =>
         if Stmt /= null then
            declare
               Dummy : Interfaces.C.int := Raw.sqlite3_finalize (Stmt);
               pragma Unreferenced (Dummy);
            begin
               Stmt := null;
            end;
         end if;
         Ada.Exceptions.Reraise_Occurrence (Error);
   end Get_Table_Row_Count;

   function Check_Schema_User_Version
     (DB      : DB_Descriptor;
      Pattern : String) return Boolean
   is
      Version : constant String := Get_Schema_User_Version (DB);
   begin
      return Version = Pattern;
   end Check_Schema_User_Version;

   function Get_Schema_User_Version (DB : DB_Descriptor) return String is
      Stmt   : Sql_Statement := null;
      Status : Integer;
   begin
      Prepare (DB => DB, SQL => "PRAGMA user_version;", Stmt => Stmt);
      Status := Step (Stmt);
      if Status /= SQLITE_ROW then
         Finalize (Stmt);
         raise SQLITE_ERROR_E with Get_Last_Sql_Error (DB);
      end if;

      declare
         Result : constant String := Column (Stmt => Stmt, Column => 0);
      begin
         Finalize (Stmt);
         return Result;
      end;
   exception
      when Error : others =>
         if Stmt /= null then
            declare
               Dummy : Interfaces.C.int := Raw.sqlite3_finalize (Stmt);
               pragma Unreferenced (Dummy);
            begin
               Stmt := null;
            end;
         end if;
         Ada.Exceptions.Reraise_Occurrence (Error);
   end Get_Schema_User_Version;

   procedure Clear_Table (DB : DB_Descriptor; Table_Name : String) is
   begin
      Exec (DB => DB, SQL => "DELETE FROM " & Table_Name & ";");
   end Clear_Table;

   --  Library info

   function Threadsafe return Integer is
   begin
      return Integer (Raw.sqlite3_threadsafe);
   end Threadsafe;

   function Lib_Version return String is
      Ptr : constant Interfaces.C.Strings.chars_ptr := Raw.sqlite3_libversion;
   begin
      if Ptr = Interfaces.C.Strings.Null_Ptr then
         return "";
      end if;
      return Interfaces.C.Strings.Value (Ptr);
   end Lib_Version;

   function Lib_Version_Number return Integer is
   begin
      return Integer (Raw.sqlite3_libversion_number);
   end Lib_Version_Number;

end Sqlite3_Interface;
