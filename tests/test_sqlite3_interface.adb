with Ada.Directories;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;           use Ada.Text_IO;
with Interfaces;            use Interfaces;
with Interfaces.C;
with Sqlite3_Interface;     use Sqlite3_Interface;

procedure Test_Sqlite3_Interface is

   Passed : Natural := 0;

   procedure Assert (Condition : Boolean; Name : String) is
   begin
      if not Condition then
         raise Program_Error with "Assertion failed: " & Name;
      end if;
      Passed := Passed + 1;
   end Assert;

   procedure Remove_If_Exists (Path : String) is
   begin
      if Ada.Directories.Exists (Path) then
         Ada.Directories.Delete_File (Path);
      end if;
   end Remove_If_Exists;

   Tmp_Disk_DB    : constant String := "/tmp/ada_sqlite_test_disk.db";
   Tmp_Backup_DB  : constant String := "/tmp/ada_sqlite_test_backup.db";
   Tmp_Corrupt_DB : constant String := "/tmp/ada_sqlite_test_corrupt.db";
   Tmp_Perm_DB    : constant String := "/tmp/ada_sqlite_test_perm.db";
   Tmp_Bad_Path   : constant String := "/tmp/ada_sqlite_nonexistent_dir_xyz/test.db";

   procedure Test_Library_Info is
   begin
      Assert (Lib_Version = "3.55.0", "Lib_Version is 3.55.0");
      Assert (Lib_Version_Number = 3055000, "Lib_Version_Number is 3055000");
      Assert (Threadsafe >= 1, "Threadsafe >= 1");
   end Test_Library_Info;

   procedure Test_Open_Close_And_V2 is
      DB           : DB_Descriptor := null;
      Raised       : Boolean := False;
      Write_Failed : Boolean := False;
   begin
      Open (DB, ":memory:");
      Assert (DB /= null, "Open :memory: sets non-null handle");
      Close (DB);
      Assert (DB = null, "Close sets handle to null");
      Close (DB);
      Assert (DB = null, "Double Close is a safe no-op");

      --  Failed open raises SQLITE_OPEN_E and leaves DB = null
      begin
         Open (DB, Tmp_Bad_Path);
      exception
         when SQLITE_OPEN_E =>
            Raised := True;
      end;
      Assert (Raised, "Open invalid path raises SQLITE_OPEN_E");
      Assert (DB = null, "Failed Open leaves DB = null");

      --  Create disk DB, then open it read-only with Open_V2
      Remove_If_Exists (Tmp_Disk_DB);
      Open (DB, Tmp_Disk_DB);
      Exec (DB, "CREATE TABLE t (id INTEGER PRIMARY KEY, val TEXT);");
      Exec (DB, "INSERT INTO t (val) VALUES ('hello');");
      Close (DB);

      Open_V2 (DB, Tmp_Disk_DB, Flags => SQLITE_OPEN_READONLY);
      Assert (DB /= null, "Open_V2 readonly succeeds");

      begin
         Exec (DB, "INSERT INTO t (val) VALUES ('fail');");
      exception
         when SQLITE_ERROR_E =>
            Write_Failed := True;
      end;
      Assert (Write_Failed, "Open_V2 readonly rejects writes");
      Close (DB);
      Remove_If_Exists (Tmp_Disk_DB);
   end Test_Open_Close_And_V2;

   procedure Test_Exec_And_Diagnostics is
      DB                 : DB_Descriptor := null;
      Invalid_SQL_Raised : Boolean := False;
      Constraint_Raised  : Boolean := False;
   begin
      Open (DB, ":memory:");
      Exec (DB, "CREATE TABLE items (id INTEGER PRIMARY KEY, code INT UNIQUE);");
      Excec (DB, "INSERT INTO items (code) VALUES (10);");
      Assert (Changes (DB) = 1, "Changes returns 1 after insert");
      Assert (Last_Insert_Rowid (DB) = 1, "Last_Insert_Rowid returns 1");

      begin
         Exec (DB, "SELECT * FROM does_not_exist;");
      exception
         when SQLITE_ERROR_E =>
            Invalid_SQL_Raised := True;
      end;
      Assert (Invalid_SQL_Raised, "Invalid SQL raises SQLITE_ERROR_E");
      Assert (Err_Code (DB) = SQLITE_ERROR, "Err_Code reflects SQLITE_ERROR");

      begin
         Exec (DB, "INSERT INTO items (code) VALUES (10);");
      exception
         when SQL_Constraint_Error =>
            Constraint_Raised := True;
      end;
      Assert (Constraint_Raised, "Unique violation raises SQL_Constraint_Error");
      Assert
        (Err_Code (DB) = SQLITE_CONSTRAINT,
         "Err_Code reflects SQLITE_CONSTRAINT");
      Assert
        (Extended_Err_Code (DB) /= 0,
         "Extended_Err_Code is non-zero after constraint error");

      Close (DB);
   end Test_Exec_And_Diagnostics;

   procedure Test_Bind_And_Column_Roundtrips is
      DB   : DB_Descriptor := null;
      Stmt : Sql_Statement := null;

      Big_I64      : constant Interfaces.Integer_64 := 5_000_000_000_123;
      Big_U64      : constant Interfaces.Unsigned_64 := 16#7FFF_FFFF_FFFF_1234#;
      Big_U32      : constant Interfaces.Unsigned_32 := 3_000_000_001;
      Double_Val   : constant Interfaces.IEEE_Float_64 := 3.141592653589793;
      Float_Val    : constant Float := 2.5;
      Utf8_Text    : constant String := "Grüß Gott, SQLite Ω!";
      Nul_Text     : constant String := "abc" & ASCII.NUL & "def";
      Unb_Text     : constant Unbounded_String := To_Unbounded_String ("Unbounded!");
      Raw_Blob     : constant Blob := (0, 1, 127, 128, 255);
      Empty_Blob   : constant Blob (1 .. 0) := (others => 0);
      Status       : Integer;
   begin
      Open (DB, ":memory:");
      Exec
        (DB,
         "CREATE TABLE all_types (" &
         "c_int INT, c_i64 INTEGER, c_u64 INTEGER, c_u32 INTEGER, " &
         "c_dbl REAL, c_flt REAL, c_bool INT, " &
         "c_str TEXT, c_empty_str TEXT, c_nul_str TEXT, c_unb TEXT, " &
         "c_blob BLOB, c_empty_blob BLOB, c_null TEXT);");

      --  Positional bindings
      Prepare
        (DB,
         "INSERT INTO all_types VALUES " &
         "(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);",
         Stmt);

      Bind (Stmt, 1, Integer'(-42));
      Bind (Stmt, 2, Big_I64);
      Bind (Stmt, 3, Interfaces.Integer_64 (Big_U64));
      Bind (Stmt, 4, Interfaces.Integer_64 (Big_U32));
      Bind (Stmt, 5, Double_Val);
      Bind (Stmt, 6, Float_Val);
      Bind (Stmt, 7, True);
      Bind (Stmt, 8, Utf8_Text);
      Bind (Stmt, 9, "");
      Bind (Stmt, 10, Nul_Text);
      Bind (Stmt, 11, Unb_Text);
      Bind (Stmt, 12, Raw_Blob);
      Bind (Stmt, 13, Empty_Blob);
      Bind_Null (Stmt, 14);

      Status := Step (Stmt);
      Assert (Status = SQLITE_DONE, "Positional insert returns SQLITE_DONE");
      Finalize (Stmt);
      Assert (Stmt = null, "Finalize sets Stmt to null");
      Finalize (Stmt);
      Assert (Stmt = null, "Double Finalize is a safe no-op");

      --  Verify row values and column metadata
      Prepare (DB, "SELECT * FROM all_types;", Stmt);
      Assert (Column_Count (Stmt) = 14, "Column_Count is 14");
      Assert (Column_Name (Stmt, 0) = "c_int", "Column_Name(0) is c_int");
      Assert (Column_Name (Stmt, 11) = "c_blob", "Column_Name(11) is c_blob");

      Status := Step (Stmt);
      Assert (Status = SQLITE_ROW, "Select returns SQLITE_ROW");

      Assert (Integer'(Column (Stmt, 0)) = -42, "Column Integer roundtrip");
      Assert
        (Interfaces.Integer_64'(Column (Stmt, 1)) = Big_I64,
         "Column Integer_64 roundtrip");
      Assert
        (Interfaces.Unsigned_64'(Column (Stmt, 2)) = Big_U64,
         "Column Unsigned_64 roundtrip");
      Assert
        (Interfaces.Unsigned_32'(Column (Stmt, 3)) = Big_U32,
         "Column Unsigned_32 roundtrip");
      Assert
        (abs (Interfaces.IEEE_Float_64'(Column (Stmt, 4)) - Double_Val) < 1.0E-14,
         "Column IEEE_Float_64 roundtrip");
      Assert
        (abs (Float'(Column (Stmt, 5)) - Float_Val) < 1.0E-5,
         "Column Float roundtrip");
      Assert (Boolean'(Column (Stmt, 6)) = True, "Column Boolean roundtrip");
      Assert (String'(Column (Stmt, 7)) = Utf8_Text, "Column UTF-8 String roundtrip");
      Assert (Column_Type (Stmt, 8) = SQLITE_TEXT, "Empty String is SQLITE_TEXT");
      Assert (String'(Column (Stmt, 8)) = "", "Empty String roundtrip");
      Assert (Column_Bytes (Stmt, 8) = 0, "Column_Bytes is 0 for empty String");
      Assert (String'(Column (Stmt, 9)) = Nul_Text, "Embedded NUL String roundtrip");
      Assert
        (Unbounded_String'(Column (Stmt, 10)) = Unb_Text,
         "Column Unbounded_String roundtrip");
      Assert (Blob'(Column (Stmt, 11)) = Raw_Blob, "Column Blob roundtrip");
      Assert (Column_Type (Stmt, 12) = SQLITE_BLOB, "Empty Blob is SQLITE_BLOB");
      Assert (Blob'(Column (Stmt, 12))'Length = 0, "Empty Blob roundtrip");
      Assert (Column_Bytes (Stmt, 12) = 0, "Column_Bytes is 0 for empty Blob");
      Assert (Is_Null (Stmt, 13), "NULL column detected via Is_Null");
      Assert (Column_Type (Stmt, 13) = SQLITE_NULL, "Column_Type is SQLITE_NULL");
      Assert (Column_Bytes (Stmt, 13) = 0, "Column_Bytes is 0 for SQL NULL");

      Status := Step (Stmt);
      Assert (Status = SQLITE_DONE, "Second Step returns SQLITE_DONE");
      Finalize (Stmt);

      --  Named parameters with ":", "@", "$" and unprefixed
      Exec (DB, "CREATE TABLE named_test (a INT, b TEXT, c REAL, d BLOB, e INT);");
      Prepare
        (DB,
         "INSERT INTO named_test VALUES (:a, @b, $c, :d, :e);",
         Stmt);
      Bind (Stmt, "a", Integer'(7));
      Bind (Stmt, ":a", Integer'(99));
      Bind (Stmt, "@b", String'("at-param"));
      Bind (Stmt, "$c", Interfaces.IEEE_Float_64'(1.25));
      Bind (Stmt, "d", Blob'(9, 8, 7));
      Bind_Null (Stmt, "e");
      Assert (Step (Stmt) = SQLITE_DONE, "Named bind insert succeeds");
      Finalize (Stmt);

      Prepare (DB, "SELECT a, b, c, d, e FROM named_test;", Stmt);
      Assert (Step (Stmt) = SQLITE_ROW, "Named select returns row");
      Assert (Integer'(Column (Stmt, 0)) = 99, "Named :a value");
      Assert (String'(Column (Stmt, 1)) = "at-param", "Named @b value");
      Assert
        (abs (Interfaces.IEEE_Float_64'(Column (Stmt, 2)) - 1.25) < 1.0E-12,
         "Named $c value");
      Assert (Blob'(Column (Stmt, 3)) = Blob'(9, 8, 7), "Named blob value");
      Assert (Is_Null (Stmt, 4), "Named Bind_Null value");
      Finalize (Stmt);

      --  Invalid boolean value raises Constraint_Error
      Exec (DB, "CREATE TABLE bad_bool (b INT); INSERT INTO bad_bool VALUES (2);");
      Prepare (DB, "SELECT b FROM bad_bool;", Stmt);
      Assert (Step (Stmt) = SQLITE_ROW, "Select bad_bool row");
      declare
         Bad_Bool_Raised : Boolean := False;
         Ignored         : Boolean;
         pragma Unreferenced (Ignored);
      begin
         begin
            Ignored := Column (Stmt, 0);
         exception
            when Constraint_Error =>
               Bad_Bool_Raised := True;
         end;
         Assert (Bad_Bool_Raised, "Column Boolean on value 2 raises Constraint_Error");
      end;
      Finalize (Stmt);

      Close (DB);
   end Test_Bind_And_Column_Roundtrips;

   procedure Test_Statement_Reuse_And_Reset is
      DB             : DB_Descriptor := null;
      Stmt           : Sql_Statement := null;
      Constraint_Hit : Boolean := False;
   begin
      Open (DB, ":memory:");
      Exec (DB, "CREATE TABLE uniq (id INT PRIMARY KEY, name TEXT);");
      Prepare (DB, "INSERT INTO uniq VALUES (?, ?);", Stmt);

      Bind (Stmt, 1, Integer'(1));
      Bind (Stmt, 2, String'("first"));
      Assert (Step (Stmt) = SQLITE_DONE, "First insert succeeds");
      Reset (Stmt);

      --  Trigger constraint violation, then recover with Reset
      Bind (Stmt, 1, Integer'(1));
      Bind (Stmt, 2, String'("duplicate"));
      begin
         declare
            S : constant Integer := Step (Stmt);
            pragma Unreferenced (S);
         begin
            null;
         end;
      exception
         when SQL_Constraint_Error =>
            Constraint_Hit := True;
      end;
      Assert (Constraint_Hit, "Duplicate insert raises SQL_Constraint_Error");

      Reset (Stmt);
      Clear_Bindings (Stmt);
      Bind (Stmt, 1, Integer'(2));
      Bind (Stmt, 2, String'("second"));
      Assert (Step (Stmt) = SQLITE_DONE, "Reuse after Reset succeeds");

      --  Step_Raw does not raise on constraint violation
      Reset (Stmt);
      Bind (Stmt, 1, Integer'(2));
      Bind (Stmt, 2, String'("raw_dup"));
      Assert
        (Step_Raw (Stmt) mod 256 = SQLITE_CONSTRAINT,
         "Step_Raw returns SQLITE_CONSTRAINT without raising");

      Finalize (Stmt);
      Close (DB);
   end Test_Statement_Reuse_And_Reset;

   procedure Test_Backup_And_Helpers is
      Src_DB            : DB_Descriptor := null;
      Bak_DB            : DB_Descriptor := null;
      Stmt              : Sql_Statement := null;
      Sample            : constant Blob := (16#DE#, 16#AD#, 16#BE#, 16#EF#);
      Missing_Raised    : Boolean := False;
      Bad_Backup_Raised : Boolean := False;
   begin
      Remove_If_Exists (Tmp_Backup_DB);
      Open (Src_DB, ":memory:");
      Exec (Src_DB, "PRAGMA user_version = 42;");
      Exec (Src_DB, "CREATE TABLE kv (k TEXT PRIMARY KEY, v BLOB);");

      Prepare (Src_DB, "INSERT INTO kv VALUES (?, ?);", Stmt);
      Bind (Stmt, 1, String'("k1"));
      Bind (Stmt, 2, Sample);
      Assert (Step (Stmt) = SQLITE_DONE, "Insert k1");
      Reset (Stmt);
      Bind (Stmt, 1, String'("k2"));
      Bind (Stmt, 2, Blob'(1, 2, 3));
      Assert (Step (Stmt) = SQLITE_DONE, "Insert k2");
      Finalize (Stmt);

      --  Helpers on Src_DB
      Assert
        (Get_Schema_User_Version (Src_DB) = "42",
         "Get_Schema_User_Version returns 42");
      Assert
        (Check_Schema_User_Version (Src_DB, "42"),
         "Check_Schema_User_Version matches 42");
      Assert
        (not Check_Schema_User_Version (Src_DB, NULL_SCHEMA_USER_VERSION),
         "Check_Schema_User_Version does not match 0");
      Assert (Get_Table_Row_Count (Src_DB, "kv") = 2, "Row count is 2");
      Assert
        (Get_Table_Row_Count (Src_DB, "kv", "WHERE k = 'k1'") = 1,
         "Filtered row count is 1");

      declare
         Cnt : Natural;
         pragma Unreferenced (Cnt);
      begin
         Cnt := Get_Table_Row_Count (Src_DB, "no_such_table");
      exception
         when SQLITE_ERROR_E =>
            Missing_Raised := True;
      end;
      Assert (Missing_Raised, "Get_Table_Row_Count on missing table raises");

      --  Backup to file and verify contents
      Backup (Src_DB, Tmp_Backup_DB);
      Close (Src_DB);

      Open (Bak_DB, Tmp_Backup_DB);
      Assert (Get_Table_Row_Count (Bak_DB, "kv") = 2, "Backup has 2 rows");
      Assert
        (Get_Schema_User_Version (Bak_DB) = "42",
         "Backup preserved user_version");
      Prepare (Bak_DB, "SELECT v FROM kv WHERE k = 'k1';", Stmt);
      Assert (Step (Stmt) = SQLITE_ROW, "Select backed up blob");
      Assert (Blob'(Column (Stmt, 0)) = Sample, "Backed up blob matches");
      Finalize (Stmt);

      Clear_Table (Bak_DB, "kv");
      Assert (Get_Table_Row_Count (Bak_DB, "kv") = 0, "Clear_Table empties table");

      begin
         Backup (Bak_DB, Tmp_Bad_Path);
      exception
         when SQLITE_ERROR_E =>
            Bad_Backup_Raised := True;
      end;
      Assert (Bad_Backup_Raised, "Invalid backup target raises SQLITE_ERROR_E");

      Close (Bak_DB);
      Remove_If_Exists (Tmp_Backup_DB);
   end Test_Backup_And_Helpers;

   procedure Test_Reset_On_Error_Safety is
      function C_Chmod
        (Path : Interfaces.C.char_array;
         Mode : Interfaces.C.unsigned) return Interfaces.C.int
        with Import, Convention => C, External_Name => "chmod";

      use type Interfaces.C.int;

      procedure Write_Garbage_File (Path : String; Content : String) is
         F : File_Type;
      begin
         Create (F, Out_File, Path);
         Put (F, Content);
         Close (F);
      end Write_Garbage_File;

      procedure Cleanup_All is
         Dummy_Rc : Interfaces.C.int;
         pragma Unreferenced (Dummy_Rc);
      begin
         if Ada.Directories.Exists (Tmp_Perm_DB) then
            Dummy_Rc := C_Chmod (Interfaces.C.To_C (Tmp_Perm_DB), 8#644#);
         end if;
         Remove_If_Exists (Tmp_Perm_DB);
         Remove_If_Exists (Tmp_Perm_DB & ".corrupt");
         Remove_If_Exists (Tmp_Corrupt_DB);
         Remove_If_Exists (Tmp_Corrupt_DB & ".corrupt");
         Remove_If_Exists (Tmp_Corrupt_DB & ".corrupt.1");
      end Cleanup_All;

      DB          : DB_Descriptor := null;
      Query_Err   : Boolean := False;
      Perm_Raised : Boolean := False;
      Chmod_Rc    : Interfaces.C.int;
   begin
      Cleanup_All;

      --  1. With Reset_On_Error => False, corrupt file is NOT touched
      Write_Garbage_File (Tmp_Corrupt_DB, "THIS IS NOT A SQLITE DATABASE");
      Open (DB, Tmp_Corrupt_DB, Reset_On_Error => False);
      begin
         Exec (DB, "SELECT * FROM sqlite_master;");
      exception
         when SQLITE_ERROR_E =>
            Query_Err := True;
      end;
      Assert (Query_Err, "Corrupt file fails on query when Reset_On_Error => False");
      Close (DB);
      Assert
        (Ada.Directories.Exists (Tmp_Corrupt_DB)
         and then not Ada.Directories.Exists (Tmp_Corrupt_DB & ".corrupt"),
         "Reset_On_Error => False leaves corrupt file untouched");

      --  2. With Reset_On_Error => True, corrupt file is quarantined to .corrupt
      Open (DB, Tmp_Corrupt_DB, Reset_On_Error => True);
      Assert (DB /= null, "Open with Reset_On_Error => True recovers corrupt DB");
      Exec (DB, "CREATE TABLE ok (x INT); INSERT INTO ok VALUES (1);");
      Assert (Get_Table_Row_Count (DB, "ok") = 1, "Recovered DB is usable");
      Close (DB);
      Assert
        (Ada.Directories.Exists (Tmp_Corrupt_DB & ".corrupt"),
         "Corrupt file was quarantined as .corrupt instead of deleted");

      --  3. Second corruption preserves .corrupt and creates .corrupt.1
      Remove_If_Exists (Tmp_Corrupt_DB);
      Write_Garbage_File (Tmp_Corrupt_DB, "SECOND CORRUPT FILE");
      Open (DB, Tmp_Corrupt_DB, Reset_On_Error => True);
      Assert (DB /= null, "Second Reset_On_Error => True recovers");
      Close (DB);
      Assert
        (Ada.Directories.Exists (Tmp_Corrupt_DB & ".corrupt")
         and then Ada.Directories.Exists (Tmp_Corrupt_DB & ".corrupt.1"),
         "Existing .corrupt preserved and .corrupt.1 created");

      --  4. Permission error (chmod 000) must NEVER delete or quarantine valid DB
      Open (DB, Tmp_Perm_DB);
      Exec (DB, "CREATE TABLE keep_me (v TEXT);");
      Exec (DB, "INSERT INTO keep_me VALUES ('precious');");
      Close (DB);

      Chmod_Rc := C_Chmod (Interfaces.C.To_C (Tmp_Perm_DB), 8#000#);
      Assert (Chmod_Rc = 0, "chmod 000 succeeded");

      begin
         Open (DB, Tmp_Perm_DB, Reset_On_Error => True);
      exception
         when SQLITE_OPEN_E =>
            Perm_Raised := True;
      end;
      Assert (Perm_Raised, "Unreadable DB raises SQLITE_OPEN_E even with Reset_On_Error => True");
      Assert (DB = null, "Failed permission Open leaves DB = null");
      Assert
        (Ada.Directories.Exists (Tmp_Perm_DB)
         and then not Ada.Directories.Exists (Tmp_Perm_DB & ".corrupt"),
         "Permission error did NOT delete or rename existing DB");

      Chmod_Rc := C_Chmod (Interfaces.C.To_C (Tmp_Perm_DB), 8#644#);
      Assert (Chmod_Rc = 0, "chmod 644 restored permissions");

      Open (DB, Tmp_Perm_DB, Reset_On_Error => False);
      Assert
        (Get_Table_Row_Count (DB, "keep_me") = 1,
         "Original data intact after permission error");
      Close (DB);

      Cleanup_All;
   exception
      when others =>
         Cleanup_All;
         raise;
   end Test_Reset_On_Error_Safety;

begin
   Test_Library_Info;
   Test_Open_Close_And_V2;
   Test_Exec_And_Diagnostics;
   Test_Bind_And_Column_Roundtrips;
   Test_Statement_Reuse_And_Reset;
   Test_Backup_And_Helpers;
   Test_Reset_On_Error_Safety;

   Put_Line ("All" & Natural'Image (Passed) & " assertions passed.");
end Test_Sqlite3_Interface;
