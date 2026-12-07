CREATE TABLE IF NOT EXISTS resistance_submissions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  k INTEGER NOT NULL CHECK (k BETWEEN 4 AND 15),
  author TEXT NOT NULL,
  resistors TEXT NOT NULL,
  best TEXT NOT NULL,
  distinct_values INTEGER,
  method TEXT NOT NULL CHECK (method IN ('auto', 'witness')),
  proof TEXT,
  exact INTEGER NOT NULL CHECK (exact IN (0, 1)),
  accepted INTEGER NOT NULL CHECK (accepted IN (0, 1)),
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_resistance_submissions_recent ON resistance_submissions (accepted, id DESC);
CREATE TABLE IF NOT EXISTS resistance_records (
  k INTEGER PRIMARY KEY CHECK (k BETWEEN 4 AND 15),
  best TEXT NOT NULL,
  author TEXT NOT NULL,
  resistors TEXT NOT NULL,
  method TEXT NOT NULL CHECK (method IN ('auto', 'witness')),
  exact INTEGER NOT NULL CHECK (exact IN (0, 1)),
  updated_at TEXT NOT NULL
);

INSERT OR IGNORE INTO resistance_records (k, best, author, resistors, method, exact, updated_at)
VALUES
  (4, '15', '起始基准', '', 'auto', 0, 'baseline'),
  (5, '31', '起始基准', '', 'auto', 0, 'baseline'),
  (6, '63', '起始基准', '', 'auto', 0, 'baseline'),
  (7, '127', '起始基准', '', 'auto', 0, 'baseline'),
  (8, '255', '起始基准', '', 'auto', 0, 'baseline'),
  (9, '511', '起始基准', '', 'auto', 0, 'baseline'),
  (10, '1023', '起始基准', '', 'auto', 0, 'baseline'),
  (11, '2047', '起始基准', '', 'auto', 0, 'baseline'),
  (12, '4095', '起始基准', '', 'auto', 0, 'baseline'),
  (13, '8191', '起始基准', '', 'auto', 0, 'baseline'),
  (14, '16383', '起始基准', '', 'auto', 0, 'baseline'),
  (15, '32767', '起始基准', '', 'auto', 0, 'baseline');
