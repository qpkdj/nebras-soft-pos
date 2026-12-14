class DbSchema {
  DbSchema._();

  static const String dbName = 'nebras_soft_pos_v2.db';
  static const int dbVersion = 1;

  // أسماء الجداول
  static const String tableSettings = 'settings';
  static const String tableCategories = 'categories';
  static const String tableProducts = 'products';
  static const String tableContacts = 'contacts';
  static const String tableInvoices = 'invoices';
  static const String tableInvoiceItems = 'invoice_items';
  static const String tableCashTransactions = 'cash_transactions';
  static const String tableWallets = 'wallets';

  // جداول النظام المحاسبي المزدوج
  static const String tableAccounts = 'accounts';
  static const String tableJournalEntries = 'journal_entries';
  static const String tableJournalLines = 'journal_lines';
  static const String tableVouchers = 'vouchers';

  static const List<String> createTableStatements = [
    '''
    CREATE TABLE IF NOT EXISTS $tableSettings (
      key TEXT PRIMARY KEY,
      value TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableCategories (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      created_at TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableProducts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      category_id INTEGER,
      barcode TEXT,
      purchase_price REAL DEFAULT 0,
      sale_price REAL DEFAULT 0,
      wholesale_price REAL DEFAULT 0,
      special_price REAL DEFAULT 0,
      stock_quantity REAL DEFAULT 0,
      min_stock REAL DEFAULT 2,
      is_active INTEGER DEFAULT 1,
      created_at TEXT,
      updated_at TEXT,
      FOREIGN KEY (category_id) REFERENCES $tableCategories (id) ON DELETE SET NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableContacts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      phone TEXT,
      address TEXT,
      type TEXT NOT NULL,
      balance REAL DEFAULT 0,
      created_at TEXT,
      updated_at TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableInvoices (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      invoice_number TEXT UNIQUE,
      type TEXT NOT NULL,
      contact_id INTEGER,
      contact_name TEXT,
      subtotal REAL DEFAULT 0,
      discount REAL DEFAULT 0,
      tax REAL DEFAULT 0,
      total REAL DEFAULT 0,
      paid REAL DEFAULT 0,
      remaining REAL DEFAULT 0,
      payment_method TEXT DEFAULT 'cash',
      payment_channel TEXT DEFAULT 'cash',
      notes TEXT,
      created_at TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableInvoiceItems (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      invoice_id INTEGER NOT NULL,
      product_id INTEGER,
      product_name TEXT NOT NULL,
      quantity REAL NOT NULL,
      unit_price REAL NOT NULL,
      cost_price REAL DEFAULT 0,
      total REAL NOT NULL,
      FOREIGN KEY (invoice_id) REFERENCES $tableInvoices (id) ON DELETE CASCADE
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableCashTransactions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      type TEXT NOT NULL,
      amount REAL NOT NULL,
      category TEXT,
      description TEXT,
      payment_channel TEXT DEFAULT 'cash',
      contact_id INTEGER,
      reference_id TEXT,
      created_at TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableWallets (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      account_number TEXT,
      qr_image_path TEXT,
      balance REAL DEFAULT 0,
      is_active INTEGER DEFAULT 1
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableAccounts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT UNIQUE NOT NULL,
      name TEXT NOT NULL,
      type TEXT NOT NULL,
      parent_code TEXT,
      is_system INTEGER DEFAULT 1,
      created_at TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableJournalEntries (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      entry_number TEXT UNIQUE,
      entry_date TEXT NOT NULL,
      description TEXT,
      reference_type TEXT,
      reference_id INTEGER,
      created_at TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableJournalLines (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      entry_id INTEGER NOT NULL,
      account_code TEXT NOT NULL,
      account_name TEXT NOT NULL,
      debit REAL DEFAULT 0,
      credit REAL DEFAULT 0,
      memo TEXT,
      FOREIGN KEY (entry_id) REFERENCES $tableJournalEntries (id) ON DELETE CASCADE
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableVouchers (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      voucher_number TEXT UNIQUE,
      type TEXT NOT NULL,
      party_type TEXT,
      party_id INTEGER,
      party_name TEXT,
      amount REAL NOT NULL,
      payment_channel TEXT DEFAULT 'cash',
      account_code TEXT,
      notes TEXT,
      created_at TEXT
    )
    ''',
  ];

  static const List<String> createIndexStatements = [
    'CREATE INDEX IF NOT EXISTS idx_products_barcode ON $tableProducts (barcode)',
    'CREATE INDEX IF NOT EXISTS idx_products_name ON $tableProducts (name)',
    'CREATE INDEX IF NOT EXISTS idx_invoices_type_date ON $tableInvoices (type, created_at)',
    'CREATE INDEX IF NOT EXISTS idx_invoice_items_inv ON $tableInvoiceItems (invoice_id)',
    'CREATE INDEX IF NOT EXISTS idx_cash_tx_date ON $tableCashTransactions (created_at)',
    'CREATE INDEX IF NOT EXISTS idx_journal_lines_code ON $tableJournalLines (account_code)',
  ];
}
