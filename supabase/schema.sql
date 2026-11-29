-- =================================================================================
-- SiamPOS Pro (version beta 0.1.6): โครงสร้างฐานข้อมูลระบบขายหน้าร้านปลีก-ส่ง
-- วิธีใช้งาน: คัดลอกโค้ดทั้งหมดนี้ไปวางในเมนู SQL Editor บน Supabase แล้วกดปุ่ม "Run"
--
-- หมายเหตุสำคัญ:
-- เมื่อกด Run แล้วหน้าเว็บขึ้นข้อความ "Success. No rows returned"
-- นั่นหมายถึง "คำสั่ง SQL ทำงานสำเร็จเรียบร้อย 100%!" (ไม่ใช่ข้อผิดพลาด)
-- เนื่องจากคำสั่ง CREATE TABLE / ALTER TABLE เป็นคำสั่งโครงสร้าง จึงไม่มีแถวข้อมูล (Rows) ส่งกลับมา
-- ให้ไปที่เมนู "Table Editor" (รูปตารางซ้ายมือ) จะเห็นตารางทั้งหมดปรากฏขึ้นทันที
-- =================================================================================

-- 0. เปิดใช้งาน UUID extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- 1. ตารางหมวดหมู่สินค้า (Categories)
CREATE TABLE IF NOT EXISTS categories (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  icon TEXT DEFAULT 'Package',
  color TEXT DEFAULT 'indigo',
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 2. ตารางหน่วยนับสินค้า (Units)
CREATE TABLE IF NOT EXISTS units (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 3. ตารางสินค้า (Products) - รองรับราคาขายส่ง, สินค้าสัมพันธ์, หลายหน่วยนับ, ถังขยะ
CREATE TABLE IF NOT EXISTS products (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  sku TEXT UNIQUE NOT NULL,
  barcode TEXT,
  name TEXT NOT NULL,
  category_id TEXT REFERENCES categories(id) ON DELETE SET NULL,
  unit TEXT NOT NULL DEFAULT 'ชิ้น',
  cost_price NUMERIC(12, 2) NOT NULL DEFAULT 0,
  retail_price NUMERIC(12, 2) NOT NULL DEFAULT 0,
  wholesale_price NUMERIC(12, 2) NOT NULL DEFAULT 0,
  wholesale_min_qty INTEGER NOT NULL DEFAULT 6,
  is_wholesale_enabled BOOLEAN DEFAULT TRUE,
  stock INTEGER NOT NULL DEFAULT 0,
  min_stock INTEGER NOT NULL DEFAULT 10,
  pack_size TEXT DEFAULT '1 ชิ้น',
  image_url TEXT,
  is_active BOOLEAN DEFAULT TRUE,
  selling_units JSONB DEFAULT '[]'::jsonb,
  linked_product_id UUID REFERENCES products(id) ON DELETE SET NULL,
  linked_deduct_qty NUMERIC(10, 2) DEFAULT 1,
  is_trashed BOOLEAN DEFAULT FALSE,
  deleted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- เพิ่มคอลัมน์ใหม่สำหรับผู้ที่มีตาราง products เดิมอยู่แล้ว (Safe Migration)
ALTER TABLE products ADD COLUMN IF NOT EXISTS is_wholesale_enabled BOOLEAN DEFAULT TRUE;
ALTER TABLE products ADD COLUMN IF NOT EXISTS selling_units JSONB DEFAULT '[]'::jsonb;
ALTER TABLE products ADD COLUMN IF NOT EXISTS linked_product_id UUID REFERENCES products(id) ON DELETE SET NULL;
ALTER TABLE products ADD COLUMN IF NOT EXISTS linked_deduct_qty NUMERIC(10, 2) DEFAULT 1;
ALTER TABLE products ADD COLUMN IF NOT EXISTS is_trashed BOOLEAN DEFAULT FALSE;
ALTER TABLE products ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;

-- 4. ตารางลูกค้า / สมาชิก / ยี่ปั๊ว (Customers)
CREATE TABLE IF NOT EXISTS customers (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  code TEXT UNIQUE NOT NULL,
  name TEXT NOT NULL,
  phone TEXT,
  customer_type TEXT NOT NULL DEFAULT 'retail' CHECK (customer_type IN ('retail', 'wholesale')),
  shop_name TEXT,
  address TEXT,
  total_spent NUMERIC(12, 2) DEFAULT 0,
  order_count INTEGER DEFAULT 0,
  points INTEGER DEFAULT 0,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 5. ตารางบิลขาย / ออเดอร์ (Orders)
CREATE TABLE IF NOT EXISTS orders (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  order_number TEXT UNIQUE NOT NULL,
  customer_id UUID REFERENCES customers(id) ON DELETE SET NULL,
  customer_name TEXT DEFAULT 'ลูกค้าทั่วไป',
  pricing_mode TEXT NOT NULL DEFAULT 'auto' CHECK (pricing_mode IN ('auto', 'retail', 'wholesale')),
  subtotal NUMERIC(12, 2) NOT NULL DEFAULT 0,
  wholesale_savings NUMERIC(12, 2) NOT NULL DEFAULT 0,
  bill_discount NUMERIC(12, 2) NOT NULL DEFAULT 0,
  tax_amount NUMERIC(12, 2) NOT NULL DEFAULT 0,
  grand_total NUMERIC(12, 2) NOT NULL DEFAULT 0,
  total_cost NUMERIC(12, 2) NOT NULL DEFAULT 0,
  payment_method TEXT NOT NULL DEFAULT 'cash' CHECK (payment_method IN ('cash', 'promptpay', 'transfer', 'credit', 'split')),
  cash_received NUMERIC(12, 2) DEFAULT 0,
  change_amount NUMERIC(12, 2) DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'completed' CHECK (status IN ('completed', 'voided')),
  note TEXT,
  items JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- beta 0.2.2: แบ่งจ่ายหลายช่องทาง (Split Payment)
-- payments เก็บยอดที่ชำระจริงต่อช่องทาง เช่น [{"method":"cash","amount":200},{"method":"promptpay","amount":150}]
ALTER TABLE orders ADD COLUMN IF NOT EXISTS payments JSONB DEFAULT '[]'::jsonb;
ALTER TABLE orders DROP CONSTRAINT IF EXISTS orders_payment_method_check;
ALTER TABLE orders ADD CONSTRAINT orders_payment_method_check
  CHECK (payment_method IN ('cash', 'promptpay', 'transfer', 'credit', 'split'));

-- beta 0.2.3: ลูกค้า B2B และระบบเครดิต (Credit Limit / Credit Term)
ALTER TABLE customers ADD COLUMN IF NOT EXISTS special_price_tier INTEGER DEFAULT 0;
ALTER TABLE customers ADD COLUMN IF NOT EXISTS tax_id VARCHAR(13);
ALTER TABLE customers ADD COLUMN IF NOT EXISTS branch_number VARCHAR(5) DEFAULT '00000';
ALTER TABLE customers ADD COLUMN IF NOT EXISTS credit_limit NUMERIC(12, 2) DEFAULT 0;
ALTER TABLE customers ADD COLUMN IF NOT EXISTS credit_term_days INTEGER DEFAULT 0;
ALTER TABLE customers ADD COLUMN IF NOT EXISTS is_blocked BOOLEAN DEFAULT FALSE;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS credit_due_date TIMESTAMPTZ;

-- การรับชำระหนี้จากลูกค้าเครดิต (Payment Receipt)
CREATE TABLE IF NOT EXISTS customer_payments (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  receipt_number TEXT UNIQUE NOT NULL,
  customer_id UUID REFERENCES customers(id) ON DELETE CASCADE,
  customer_name TEXT,
  amount NUMERIC(12, 2) NOT NULL CHECK (amount > 0),
  method TEXT NOT NULL DEFAULT 'cash' CHECK (method IN ('cash', 'promptpay', 'transfer')),
  note TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- beta 0.2.4: ใบวางบิล (Billing Note) รวมบิลเครดิตค้างชำระของลูกค้า
-- bills เก็บรายการบิลและยอดค้าง ณ วันที่วางบิล [{order_id, order_number, order_date, due_date, amount}]
CREATE TABLE IF NOT EXISTS billing_notes (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  billing_number TEXT UNIQUE NOT NULL,
  customer_id UUID REFERENCES customers(id) ON DELETE CASCADE,
  customer_name TEXT,
  customer_tax_id VARCHAR(13),
  customer_branch VARCHAR(5) DEFAULT '00000',
  customer_address TEXT,
  order_ids JSONB NOT NULL DEFAULT '[]'::jsonb,
  bills JSONB NOT NULL DEFAULT '[]'::jsonb,
  total NUMERIC(12, 2) NOT NULL DEFAULT 0,
  payment_due_date TIMESTAMPTZ,
  note TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- beta 0.2.5: บันทึกความเคลื่อนไหวสต็อก (Stock Ledger) ทุกครั้งที่สต็อกเปลี่ยน
-- id สร้างจากฝั่งแอป เพื่อรวมข้อมูลกับในเครื่องได้โดยไม่ซ้ำ / change_qty และ balance_after เป็นหน่วยฐานของสินค้าหลัก
CREATE TABLE IF NOT EXISTS stock_ledger (
  id TEXT PRIMARY KEY,
  product_id TEXT NOT NULL,
  product_name TEXT,
  sku TEXT,
  unit TEXT,
  movement_type TEXT NOT NULL CHECK (movement_type IN ('SALE', 'VOID', 'IMPORT', 'ADJUST', 'EDIT', 'OPENING', 'RETURN')),
  change_qty NUMERIC(12, 4) NOT NULL,
  balance_after NUMERIC(12, 4) NOT NULL,
  reference_doc TEXT,
  reason TEXT,
  approved_by TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_stock_ledger_product ON stock_ledger (product_id, created_at DESC);

-- ต้นทุนแบบเฉลี่ยเคลื่อนที่ต้องการทศนิยมมากกว่า 2 ตำแหน่ง
ALTER TABLE products ALTER COLUMN cost_price TYPE NUMERIC(12, 4);

-- beta 0.2.6: จุดสั่งซื้อซ้ำ (Reorder Point) ต่อสินค้า (NULL = ใช้ค่าเริ่มต้น: รอสินค้า 7 วัน / สต็อกสำรอง = min_stock)
ALTER TABLE products ADD COLUMN IF NOT EXISTS lead_time_days INTEGER;
ALTER TABLE products ADD COLUMN IF NOT EXISTS safety_stock NUMERIC(12, 2);

-- beta 0.2.7: ใบกำกับภาษีเต็มรูปแบบ (Full Tax Invoice) เลขที่เรียงต่อเนื่องรายเดือน ห้ามซ้ำ
CREATE TABLE IF NOT EXISTS tax_invoices (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  invoice_number TEXT UNIQUE NOT NULL,
  order_id TEXT,
  order_number TEXT NOT NULL,
  buyer_name TEXT NOT NULL,
  buyer_tax_id VARCHAR(13),
  buyer_branch VARCHAR(5) DEFAULT '00000',
  buyer_address TEXT,
  items JSONB NOT NULL DEFAULT '[]'::jsonb,
  bill_discount NUMERIC(12, 2) DEFAULT 0,
  base_amount NUMERIC(12, 2) NOT NULL,
  vat_amount NUMERIC(12, 2) NOT NULL,
  total_amount NUMERIC(12, 2) NOT NULL,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'cancelled')),
  created_at TIMESTAMPTZ DEFAULT NOW()
);
-- 1 บิลขายออกใบกำกับเต็มรูปที่ใช้งานได้ 1 ฉบับ
CREATE UNIQUE INDEX IF NOT EXISTS idx_tax_invoices_active_order
  ON tax_invoices (order_number) WHERE status = 'active';

-- beta 0.2.8: ผู้ใช้งานและบทบาท (RBAC) — เก็บ PIN เป็น SHA-256 + salt เท่านั้น
-- หมายเหตุ: เป็นการจำกัดสิทธิ์ในตัวแอป ตารางนี้ยังอ่านได้ด้วย anon key จนกว่าจะเปลี่ยนไปใช้ Supabase Auth
CREATE TABLE IF NOT EXISTS app_users (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('admin', 'manager', 'cashier', 'wholesale', 'warehouse', 'accountant')),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  pin_salt TEXT NOT NULL,
  pin_hash TEXT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS created_by_name TEXT;

-- beta 0.2.9: ใบลดหนี้ (CN) / ใบเพิ่มหนี้ (DN) อ้างอิงใบกำกับภาษีเต็มรูป เลขที่เรียงต่อเนื่องรายเดือน ห้ามซ้ำ
CREATE TABLE IF NOT EXISTS tax_notes (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  note_number TEXT UNIQUE NOT NULL,
  note_type TEXT NOT NULL CHECK (note_type IN ('credit', 'debit')),
  invoice_number TEXT NOT NULL,
  invoice_date TIMESTAMPTZ,
  order_number TEXT,
  buyer_name TEXT,
  buyer_tax_id VARCHAR(13),
  buyer_branch VARCHAR(5) DEFAULT '00000',
  buyer_address TEXT,
  reason TEXT NOT NULL,
  items JSONB NOT NULL DEFAULT '[]'::jsonb,
  original_total NUMERIC(12, 2) NOT NULL,
  base_amount NUMERIC(12, 2) NOT NULL,
  vat_amount NUMERIC(12, 2) NOT NULL,
  total_amount NUMERIC(12, 2) NOT NULL,
  restocked BOOLEAN DEFAULT FALSE,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'cancelled')),
  created_at TIMESTAMPTZ DEFAULT NOW()
);
-- beta 0.3.0: ใบตรวจนับสต็อกแบบ Blind Count (id สร้างจากฝั่งแอปเพื่อ upsert ได้)
-- items: [{product_id, product_name, sku, barcode, unit, cost_price, counted_qty, system_qty}]
CREATE TABLE IF NOT EXISTS stock_counts (
  id TEXT PRIMARY KEY,
  count_number TEXT UNIQUE NOT NULL,
  scope_label TEXT,
  status TEXT NOT NULL DEFAULT 'counting' CHECK (status IN ('counting', 'submitted', 'approved', 'cancelled')),
  items JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_by TEXT,
  submitted_by TEXT,
  submitted_at TIMESTAMPTZ,
  approved_by TEXT,
  approved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- beta 0.3.1: Lot / วันหมดอายุ (FEFO/FIFO) ล็อตเป็นบัญชีย่อยของสต็อกสินค้าหลักที่เปิด track_lots
ALTER TABLE products ADD COLUMN IF NOT EXISTS track_lots BOOLEAN DEFAULT FALSE;
ALTER TABLE products ADD COLUMN IF NOT EXISTS lot_strategy TEXT DEFAULT 'FEFO' CHECK (lot_strategy IN ('FEFO', 'FIFO'));
CREATE TABLE IF NOT EXISTS product_lots (
  id TEXT PRIMARY KEY,
  product_id TEXT NOT NULL,
  product_name TEXT,
  lot_number TEXT NOT NULL,
  expiry_date DATE,
  received_qty NUMERIC(12, 4) NOT NULL DEFAULT 0,
  remaining_qty NUMERIC(12, 4) NOT NULL DEFAULT 0,
  cost_price NUMERIC(12, 4) DEFAULT 0,
  received_at TIMESTAMPTZ DEFAULT NOW(),
  reference_doc TEXT,
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_product_lots_product ON product_lots (product_id, expiry_date);

-- beta 0.3.3: หลายคลัง + ใบโอนสต็อก 2 ขั้น (In-Transit -> Received)
-- สต็อกรวมยังอยู่ที่ products.stock / inventory_balances เก็บเฉพาะคลังที่ไม่ใช่หน้าร้าน + ยอดระหว่างโอน (warehouse_id = 'wh-transit')
-- ยอดหน้าร้าน = products.stock - ผลรวม inventory_balances ของสินค้านั้น (ทุก id เป็น id ฝั่งแอป ใช้ upsert)
CREATE TABLE IF NOT EXISTS warehouses (
  id TEXT PRIMARY KEY,
  code TEXT,
  name TEXT NOT NULL,
  type TEXT DEFAULT 'other',
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE TABLE IF NOT EXISTS inventory_balances (
  id TEXT PRIMARY KEY, -- '<warehouse_id>:<product_id>'
  warehouse_id TEXT NOT NULL,
  product_id TEXT NOT NULL,
  physical_qty NUMERIC(12, 4) NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_inventory_balances_product ON inventory_balances (product_id);
CREATE TABLE IF NOT EXISTS stock_transfers (
  id TEXT PRIMARY KEY,
  transfer_number TEXT NOT NULL,
  from_warehouse_id TEXT NOT NULL,
  to_warehouse_id TEXT NOT NULL,
  items JSONB NOT NULL DEFAULT '[]'::jsonb,
  status TEXT NOT NULL DEFAULT 'in_transit' CHECK (status IN ('in_transit', 'received', 'cancelled')),
  note TEXT,
  created_by_name TEXT,
  received_by_name TEXT,
  received_at TIMESTAMPTZ,
  cancelled_by_name TEXT,
  cancelled_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- beta 0.3.4: ใบสั่งขายส่ง / จองสินค้า (Reserved Stock) ATP = products.stock - ผลรวม base_qty ของใบที่ status = 'reserved'
-- items: [{ product_id, master_product_id, product_name, sku, unit, qty, base_qty }]
CREATE TABLE IF NOT EXISTS sales_orders (
  id TEXT PRIMARY KEY,
  so_number TEXT NOT NULL,
  customer_id TEXT,
  customer_name TEXT,
  items JSONB NOT NULL DEFAULT '[]'::jsonb,
  due_date DATE,
  note TEXT,
  status TEXT NOT NULL DEFAULT 'reserved' CHECK (status IN ('reserved', 'fulfilled', 'cancelled')),
  order_number TEXT,
  created_by_name TEXT,
  fulfilled_by_name TEXT,
  fulfilled_at TIMESTAMPTZ,
  cancelled_by_name TEXT,
  cancelled_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_sales_orders_status ON sales_orders (status);

-- รับคืนสินค้าจากใบลดหนี้บันทึกใน Stock Ledger เป็นประเภท RETURN
ALTER TABLE stock_ledger DROP CONSTRAINT IF EXISTS stock_ledger_movement_type_check;
ALTER TABLE stock_ledger ADD CONSTRAINT stock_ledger_movement_type_check
  CHECK (movement_type IN ('SALE', 'VOID', 'IMPORT', 'ADJUST', 'EDIT', 'OPENING', 'RETURN'));

-- 6. ตารางรายการสินค้าในบิล (Order Items)
CREATE TABLE IF NOT EXISTS order_items (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  order_id UUID REFERENCES orders(id) ON DELETE CASCADE,
  product_id UUID REFERENCES products(id) ON DELETE SET NULL,
  sku TEXT,
  product_name TEXT NOT NULL,
  unit TEXT,
  quantity INTEGER NOT NULL,
  unit_price NUMERIC(12, 2) NOT NULL,
  original_retail_price NUMERIC(12, 2) NOT NULL,
  cost_price NUMERIC(12, 2) NOT NULL DEFAULT 0,
  is_wholesale_applied BOOLEAN DEFAULT FALSE,
  subtotal NUMERIC(12, 2) NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- สร้าง Indexes เพื่อความรวดเร็วในการค้นหาบาร์โค้ดและประวัติการขาย
CREATE INDEX IF NOT EXISTS idx_products_sku ON products(sku);
CREATE INDEX IF NOT EXISTS idx_products_barcode ON products(barcode);
CREATE INDEX IF NOT EXISTS idx_products_category ON products(category_id);
CREATE INDEX IF NOT EXISTS idx_products_linked ON products(linked_product_id);
CREATE INDEX IF NOT EXISTS idx_orders_created_at ON orders(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_order_number ON orders(order_number);

-- =================================================================================
-- การตั้งค่า Row Level Security (RLS) เพื่ออนุญาตการอ่าน-เขียนข้อมูล
-- =================================================================================
ALTER TABLE categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE units ENABLE ROW LEVEL SECURITY;
ALTER TABLE products ENABLE ROW LEVEL SECURITY;
ALTER TABLE customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE customer_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE billing_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE stock_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE tax_invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE tax_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE stock_counts ENABLE ROW LEVEL SECURITY;
ALTER TABLE product_lots ENABLE ROW LEVEL SECURITY;
ALTER TABLE warehouses ENABLE ROW LEVEL SECURITY;
ALTER TABLE inventory_balances ENABLE ROW LEVEL SECURITY;
ALTER TABLE stock_transfers ENABLE ROW LEVEL SECURITY;
ALTER TABLE sales_orders ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public access to sales_orders" ON sales_orders;
CREATE POLICY "Allow public access to sales_orders" ON sales_orders FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to warehouses" ON warehouses;
CREATE POLICY "Allow public access to warehouses" ON warehouses FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow public access to inventory_balances" ON inventory_balances;
CREATE POLICY "Allow public access to inventory_balances" ON inventory_balances FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow public access to stock_transfers" ON stock_transfers;
CREATE POLICY "Allow public access to stock_transfers" ON stock_transfers FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to product_lots" ON product_lots;
CREATE POLICY "Allow public access to product_lots" ON product_lots FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to stock_counts" ON stock_counts;
CREATE POLICY "Allow public access to stock_counts" ON stock_counts FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to tax_notes" ON tax_notes;
CREATE POLICY "Allow public access to tax_notes" ON tax_notes FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to app_users" ON app_users;
CREATE POLICY "Allow public access to app_users" ON app_users FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to tax_invoices" ON tax_invoices;
CREATE POLICY "Allow public access to tax_invoices" ON tax_invoices FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to stock_ledger" ON stock_ledger;
CREATE POLICY "Allow public access to stock_ledger" ON stock_ledger FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to billing_notes" ON billing_notes;
CREATE POLICY "Allow public access to billing_notes" ON billing_notes FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to customer_payments" ON customer_payments;
CREATE POLICY "Allow public access to customer_payments" ON customer_payments FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to categories" ON categories;
CREATE POLICY "Allow public access to categories" ON categories FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to units" ON units;
CREATE POLICY "Allow public access to units" ON units FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to products" ON products;
CREATE POLICY "Allow public access to products" ON products FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to customers" ON customers;
CREATE POLICY "Allow public access to customers" ON customers FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to orders" ON orders;
CREATE POLICY "Allow public access to orders" ON orders FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow public access to order_items" ON order_items;
CREATE POLICY "Allow public access to order_items" ON order_items FOR ALL USING (true) WITH CHECK (true);

-- =================================================================================
-- ข้อมูลตัวอย่างเริ่มต้น (Seed Data)
-- =================================================================================
INSERT INTO categories (id, name, icon, color) VALUES
  ('beverages', 'เครื่องดื่ม & น้ำอัดลม', 'CupSoda', 'blue'),
  ('dry-food', 'อาหารแห้ง & บะหมี่', 'Soup', 'amber'),
  ('seasoning', 'เครื่องปรุง & น้ำมันพืช', 'Flame', 'rose'),
  ('snacks', 'ขนมขบเคี้ยว & นม', 'Cookie', 'purple'),
  ('household', 'ของใช้ในครัวเรือน', 'Sparkles', 'emerald'),
  ('packaging', 'ถุงพลาสติก & บรรจุภัณฑ์', 'ShoppingBag', 'slate')
ON CONFLICT DO NOTHING;

INSERT INTO units (id, name) VALUES
  ('unit-1', 'ชิ้น'),
  ('unit-2', 'แพ็ค'),
  ('unit-3', 'ลัง'),
  ('unit-4', 'ขวด'),
  ('unit-5', 'กระป๋อง'),
  ('unit-6', 'ซอง'),
  ('unit-7', 'ถุง'),
  ('unit-8', 'โหล')
ON CONFLICT DO NOTHING;

INSERT INTO products (sku, barcode, name, category_id, unit, cost_price, retail_price, wholesale_price, wholesale_min_qty, is_wholesale_enabled, stock, min_stock, pack_size, image_url) VALUES
  ('BEV-001', '8851959132012', 'น้ำดื่มคริสตัล 600 มล. (แพ็ค 12 ขวด)', 'beverages', 'แพ็ค', 44.00, 58.00, 50.00, 5, true, 85, 15, '12 ขวด/แพ็ค', 'https://images.unsplash.com/photo-1548839140-29a749e1cf4d?auto=format&fit=crop&w=400&q=80'),
  ('BEV-002', '8851959141014', 'โค้ก รสออริจินัล 325 มล.', 'beverages', 'กระป๋อง', 11.50, 16.00, 13.50, 6, true, 140, 24, '6 กระป๋องได้ราคาส่ง', 'https://images.unsplash.com/photo-1622483767028-3f66f32aef97?auto=format&fit=crop&w=400&q=80'),
  ('BEV-003', '8850228000109', 'เอ็ม-150 เครื่องดื่มชูกำลัง', 'beverages', 'ขวด', 8.50, 12.00, 10.00, 10, true, 200, 30, '10 ขวด (ยกกล่อง)', 'https://images.unsplash.com/photo-1513558161293-cdaf765ed2fd?auto=format&fit=crop&w=400&q=80'),
  ('DRY-001', '8850987101083', 'มาม่าต้มยำกุ้งน้ำข้น 55 กรัม', 'dry-food', 'ซอง', 5.20, 7.00, 6.00, 10, true, 320, 50, '10 ซอง / 30 ซอง(กล่อง)', 'https://images.unsplash.com/photo-1612929633738-8fe44f7ec841?auto=format&fit=crop&w=400&q=80'),
  ('DRY-002', '8850124003850', 'ปลากระป๋องโรซ่า ซอสมะเขือเทศ 155 กรัม', 'dry-food', 'กระป๋อง', 16.00, 22.00, 19.00, 10, true, 95, 20, '10 กระป๋อง (แพ็ค)', 'https://images.unsplash.com/photo-1534483509719-3feaee7c30da?auto=format&fit=crop&w=400&q=80'),
  ('DRY-003', '8852011100055', 'ข้าวหอมมะลิแท้ 100% ถุง 5 กก.', 'dry-food', 'ถุง', 138.00, 179.00, 162.00, 3, true, 42, 10, '5 กก./ถุง', 'https://images.unsplash.com/photo-1586201375761-83865001e31c?auto=format&fit=crop&w=400&q=80'),
  ('SEA-001', '8850210000117', 'น้ำมันถั่วเหลือง องุ่น 1 ลิตร', 'seasoning', 'ขวด', 47.00, 62.00, 55.00, 12, true, 64, 12, '12 ขวด (ยกลัง)', 'https://images.unsplash.com/photo-1474979266404-7eaacbcd87c5?auto=format&fit=crop&w=400&q=80'),
  ('SEA-002', '8850206001012', 'น้ำปลาแท้ตราชั่งทอง 700 มล.', 'seasoning', 'ขวด', 25.00, 35.00, 30.00, 6, true, 48, 12, '6 ขวด / 12 ขวด', 'https://images.unsplash.com/photo-1596040033229-a9821ebd058d?auto=format&fit=crop&w=400&q=80'),
  ('SEA-003', '8850029010116', 'น้ำตาลทรายขาว มิตรผล 1 กก.', 'seasoning', 'ถุง', 22.50, 28.00, 25.50, 10, true, 110, 20, '10 ถุงขึ้นไปได้ราคาส่ง', 'https://images.unsplash.com/photo-1581441363689-1f3c3c414635?auto=format&fit=crop&w=400&q=80'),
  ('SNK-001', '8850188260114', 'นมกล่อง UHT โฟร์โมสต์ รสจืด 225 มล. (แพ็ค 6)', 'snacks', 'แพ็ค', 59.00, 75.00, 68.00, 6, true, 54, 12, '6 แพ็ค (1 ลัง = 36 กล่อง)', 'https://images.unsplash.com/photo-1563636619-e9143da7973b?auto=format&fit=crop&w=400&q=80'),
  ('SNK-002', '8850718801015', 'มันฝรั่งทอดกรอบ เลย์ รสมันฝรั่งแท้ 48 กรัม', 'snacks', 'ซอง', 15.00, 20.00, 17.50, 6, true, 72, 15, '6 ซองขึ้นไปราคาส่ง', 'https://images.unsplash.com/photo-1566478989037-eec170784d0b?auto=format&fit=crop&w=400&q=80'),
  ('HOU-001', '8851932150125', 'น้ำยาล้างจาน ซันไลต์ เลมอนเทอร์โบ 500 มล.', 'household', 'ถุงเติม', 23.00, 32.00, 27.50, 6, true, 8, 15, 'ถุงเติม 500 มล.', 'https://images.unsplash.com/photo-1585421514738-01798e348b17?auto=format&fit=crop&w=400&q=80'),
  ('HOU-002', '8850007210118', 'ผงซักฟอก บรีส เอกเซล 1,500 กรัม', 'household', 'ถุง', 98.00, 135.00, 118.00, 4, true, 6, 10, '1.5 กก./ถุง', 'https://images.unsplash.com/photo-1582735689369-4fe89db7114c?auto=format&fit=crop&w=400&q=80'),
  ('PKG-001', '8859001102011', 'ถุงหูหิ้วใส เกรด A ขนาด 8x16 นิ้ว (ครึ่งกิโล)', 'packaging', 'ห่อ', 32.00, 45.00, 38.00, 5, true, 65, 10, '500 กรัม/ห่อ', 'https://images.unsplash.com/photo-1605600659908-0ef719419d41?auto=format&fit=crop&w=400&q=80')
ON CONFLICT DO NOTHING;

INSERT INTO customers (code, name, phone, customer_type, shop_name, address, total_spent, order_count, points) VALUES
  ('CUS-001', 'เจ๊พร มินิมาร์ท (ลูกค้ายี่ปั๊ว)', '081-234-5678', 'wholesale', 'ร้านเจ๊พร ของชำปากซอย 5', '128/4 ซอยสุขุมวิท 55', 28450.00, 18, 284),
  ('CUS-002', 'เฮียชัย ร้านอาหารตามสั่ง', '089-876-5432', 'wholesale', 'ครัวเฮียชัย โต้รุ่ง', '45 ถ.พระราม 4', 15900.00, 12, 159),
  ('CUS-003', 'คุณสมชาย ใจดี', '086-111-2233', 'retail', '-', 'หมู่บ้านสุขสันต์ ซอย 2', 2450.00, 7, 24),
  ('CUS-004', 'ร้านกาแฟโบราณ น้องเมย์', '092-345-6789', 'wholesale', 'เมย์ คอฟฟี่ & ชานม', 'หน้าตลาดสดเทศบาล', 9820.00, 9, 98)
ON CONFLICT DO NOTHING;

-- =================================================================================
-- beta 0.3.6 (ส่วน A): บิลขาย / ยกเลิกบิล แบบ Transaction เดียวบนฐานข้อมูล (RPC)
-- รันได้ทันที แอปเวอร์ชันเก่ายังใช้งานได้ / แอปตั้งแต่ beta 0.3.6 จะเรียกฟังก์ชันนี้แทนการส่งหลายคำสั่ง
-- - create_order: บันทึกบิล + ตัดสต็อกแบบ stock = stock - qty (ยอมติดลบ) + Stock Ledger + ล็อต
--   id ของบิลสร้างจากฝั่งแอป ส่งซ้ำได้ (id เดิม = ไม่บันทึกซ้ำ) / เลขที่บิลชนกับบิลอื่น = ต่อท้ายให้ไม่ซ้ำ
-- - void_order: ยกเลิกเฉพาะบิลที่ยัง completed + คืนสต็อก + Ledger + คืนล็อต
-- - p_lots: [{ row: {...product_lots}, delta }] บวก/ลบยอดคงเหลือของล็อตบนฐานข้อมูล (ไม่เขียนทับยอดของเครื่องอื่น)
-- =================================================================================

-- siampos_apply_lot_deltas: ย้ายไปไว้ท้ายไฟล์ (Migration beta 0.3.20 — แก้ชื่อตัวแปรชนกับ alias)

-- บันทึก Ledger โดยใช้ยอดคงเหลือจริงหลังตัด/คืนสต็อกบนฐานข้อมูล (p_balances: { product_id: stock })
CREATE OR REPLACE FUNCTION siampos_insert_ledger(p_ledger JSONB, p_balances JSONB, p_reference TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO stock_ledger (id, product_id, product_name, sku, unit, movement_type, change_qty, balance_after, reference_doc, reason, approved_by, created_at)
  SELECT
    e->>'id', e->>'product_id', e->>'product_name', e->>'sku', e->>'unit', e->>'movement_type',
    COALESCE((e->>'change_qty')::numeric, 0),
    COALESCE((p_balances->>(e->>'product_id'))::numeric, (e->>'balance_after')::numeric, 0),
    COALESCE(p_reference, e->>'reference_doc'), e->>'reason', e->>'approved_by',
    COALESCE((e->>'created_at')::timestamptz, NOW())
  FROM jsonb_array_elements(COALESCE(p_ledger, '[]'::jsonb)) e
  ON CONFLICT (id) DO NOTHING;
END;
$$;

-- create_order: ย้ายไปไว้ท้ายไฟล์ (Migration beta 0.3.23 — ปิดใบสั่งขายในบิลเดียวกัน + บันทึกสาขาที่ขาย)

CREATE OR REPLACE FUNCTION void_order(
  p_order_id UUID DEFAULT NULL,
  p_order_number TEXT DEFAULT NULL,
  p_restores JSONB DEFAULT '[]'::jsonb,
  p_ledger JSONB DEFAULT '[]'::jsonb,
  p_lots JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB LANGUAGE plpgsql AS $$
DECLARE
  v_order RECORD;
  v_stock NUMERIC;
  v_balances JSONB := '{}'::jsonb;
  d JSONB;
BEGIN
  -- ล็อกแถวบิลไว้ กันสองเครื่องยกเลิกบิลเดียวกันพร้อมกันแล้วคืนสต็อกซ้ำ
  IF p_order_id IS NOT NULL THEN
    SELECT id, order_number, status INTO v_order FROM orders WHERE id = p_order_id FOR UPDATE;
  ELSE
    SELECT id, order_number, status INTO v_order FROM orders WHERE order_number = p_order_number LIMIT 1 FOR UPDATE;
  END IF;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'not_found');
  END IF;
  IF v_order.status <> 'completed' THEN
    RETURN jsonb_build_object('status', 'already_voided', 'order_number', v_order.order_number);
  END IF;

  UPDATE orders SET status = 'voided' WHERE id = v_order.id;

  FOR d IN SELECT * FROM jsonb_array_elements(COALESCE(p_restores, '[]'::jsonb)) LOOP
    UPDATE products
      SET stock = stock + COALESCE((d->>'qty')::numeric, 0), updated_at = NOW()
      WHERE id::text = d->>'product_id'
      RETURNING stock INTO v_stock;
    IF FOUND THEN
      v_balances := v_balances || jsonb_build_object(d->>'product_id', v_stock);
    END IF;
  END LOOP;

  PERFORM siampos_insert_ledger(p_ledger, v_balances, v_order.order_number);
  PERFORM siampos_apply_lot_deltas(p_lots);
  DELETE FROM lot_consumptions WHERE reference_doc = v_order.order_number;

  RETURN jsonb_build_object('status', 'voided', 'order_number', v_order.order_number, 'balances', v_balances);
END;
$$;

-- =================================================================================
-- beta 0.3.7 (Phase 2 ขั้นที่ 1): ย้ายข้อมูลที่ยังอยู่ในเครื่องขึ้นฐานข้อมูล
-- ตารางใหม่: suppliers, stock_imports, wholesale_rules, special_rules, shop_settings, lot_consumptions
-- นโยบาย RLS ใช้ TO authenticated (ต้องล็อกอินบัญชีร้านก่อนจึงเข้าถึงได้)
-- =================================================================================

ALTER TABLE product_lots ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ DEFAULT NOW();
ALTER TABLE customers ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();

-- 1. ตารางผู้ผลิต / ซัพพลายเออร์ (Suppliers)
CREATE TABLE IF NOT EXISTS suppliers (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  address TEXT DEFAULT '',
  tambon TEXT DEFAULT '',
  amphoe TEXT DEFAULT '',
  province TEXT DEFAULT '',
  zipcode TEXT DEFAULT '',
  phone TEXT DEFAULT '',
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 2. ตารางใบนำเข้าสินค้า / ใบสั่งซื้อ (Stock Imports / PO)
CREATE TABLE IF NOT EXISTS stock_imports (
  id TEXT PRIMARY KEY,
  import_number TEXT UNIQUE NOT NULL,
  supplier_id TEXT,
  supplier_name TEXT DEFAULT '-',
  supplier_phone TEXT DEFAULT '',
  warehouse_id TEXT DEFAULT 'wh-front',
  items JSONB NOT NULL DEFAULT '[]'::jsonb,
  total_items NUMERIC(12, 2) NOT NULL DEFAULT 0,
  total_discount NUMERIC(12, 2) NOT NULL DEFAULT 0,
  grand_total NUMERIC(12, 2) NOT NULL DEFAULT 0,
  note TEXT DEFAULT '',
  status TEXT NOT NULL DEFAULT 'completed' CHECK (status IN ('pending', 'in_transit', 'completed', 'cancelled')),
  status_history JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_stock_imports_created_at ON stock_imports (created_at DESC);

-- 3. ตารางกฎราคาขายส่งหลายระดับ (Wholesale Rules 1-10 ขั้น)
CREATE TABLE IF NOT EXISTS wholesale_rules (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'single' CHECK (type IN ('single', 'group')),
  target_type TEXT NOT NULL DEFAULT 'single' CHECK (target_type IN ('single', 'group')),
  product_id TEXT,
  product_ids JSONB NOT NULL DEFAULT '[]'::jsonb,
  tiers JSONB NOT NULL DEFAULT '[]'::jsonb,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 4. ตารางกฎราคาพิเศษตามขั้นสิทธิลูกค้า (Special Rules 1-10 ขั้น)
CREATE TABLE IF NOT EXISTS special_rules (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'single' CHECK (type IN ('single', 'group')),
  target_type TEXT NOT NULL DEFAULT 'single' CHECK (target_type IN ('single', 'group')),
  product_id TEXT,
  product_ids JSONB NOT NULL DEFAULT '[]'::jsonb,
  tiers JSONB NOT NULL DEFAULT '[]'::jsonb,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 5. ตารางค่าตั้งร้านที่ใช้ร่วมกันทุกเครื่อง (Shop Settings — แถวเดียว id = 'default')
CREATE TABLE IF NOT EXISTS shop_settings (
  id TEXT PRIMARY KEY DEFAULT 'default',
  shop_name TEXT NOT NULL DEFAULT 'สยามค้าปลีก-ส่ง (SiamPOS Pro)',
  shop_address TEXT DEFAULT '',
  shop_phone TEXT DEFAULT '',
  footer_text TEXT DEFAULT '',
  promptpay_id TEXT DEFAULT '',
  vat_registered BOOLEAN NOT NULL DEFAULT FALSE,
  shop_tax_id VARCHAR(13) DEFAULT '',
  shop_branch VARCHAR(5) DEFAULT '00000',
  vat_mode TEXT NOT NULL DEFAULT 'no_vat' CHECK (vat_mode IN ('no_vat', 'vat_in', 'vat_out')),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 6. ตารางประวัติการตัดล็อตตามเลขที่เอกสาร (Lot Consumptions — ใช้คืนล็อตเดิมเมื่อยกเลิกบิลข้ามเครื่อง)
CREATE TABLE IF NOT EXISTS lot_consumptions (
  id TEXT PRIMARY KEY, -- '<reference_doc>:<product_id>'
  reference_doc TEXT NOT NULL,
  product_id TEXT NOT NULL,
  consumed JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_lot_consumptions_ref ON lot_consumptions (reference_doc);

-- เปิด RLS และอนุญาตเฉพาะผู้ใช้ที่ล็อกอินบัญชีร้านแล้ว (TO authenticated)
ALTER TABLE suppliers ENABLE ROW LEVEL SECURITY;
ALTER TABLE stock_imports ENABLE ROW LEVEL SECURITY;
ALTER TABLE wholesale_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE shop_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE lot_consumptions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated access to suppliers" ON suppliers;
CREATE POLICY "Authenticated access to suppliers" ON suppliers FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated access to stock_imports" ON stock_imports;
CREATE POLICY "Authenticated access to stock_imports" ON stock_imports FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated access to wholesale_rules" ON wholesale_rules;
CREATE POLICY "Authenticated access to wholesale_rules" ON wholesale_rules FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated access to special_rules" ON special_rules;
CREATE POLICY "Authenticated access to special_rules" ON special_rules FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated access to shop_settings" ON shop_settings;
CREATE POLICY "Authenticated access to shop_settings" ON shop_settings FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated access to lot_consumptions" ON lot_consumptions;
CREATE POLICY "Authenticated access to lot_consumptions" ON lot_consumptions FOR ALL TO authenticated USING (true) WITH CHECK (true);

-- ให้ PostgREST รู้จักตารางและฟังก์ชันใหม่ทันที
NOTIFY pgrst, 'reload schema';


-- beta 0.3.6 (ส่วน B): ปิดการเข้าถึงแบบสาธารณะ (RLS ต้องล็อกอิน) แยกไว้ในไฟล์ supabase/lockdown-rls.sql
-- ห้ามรันก่อนสร้างบัญชีร้านและ deploy แอป beta 0.3.6 (ดูขั้นตอนในไฟล์นั้น)


-- =====================================================================
-- Migration beta 0.3.13: ค่าตั้งร้านแบบรวมศูนย์ (ใบเสร็จ / กติกาการขาย)
-- ค่าตั้งทั้งหมดใน src/utils/shopConfig.js เก็บเป็น JSON ในคอลัมน์เดียว (เพิ่มค่าใหม่ไม่ต้องแก้ตาราง)
-- ถ้ายังไม่รัน แอปจะบันทึกเฉพาะคอลัมน์เดิม และค่าตั้งใหม่จะอยู่แค่ในเครื่องที่ตั้ง
-- =====================================================================
ALTER TABLE shop_settings ADD COLUMN IF NOT EXISTS config JSONB NOT NULL DEFAULT '{}'::jsonb;
NOTIFY pgrst, 'reload schema';


-- =====================================================================
-- Migration beta 0.3.14: บทบาทที่ร้านสร้างเอง (สิทธิ์ผู้ใช้แบบกำหนดเอง)
-- ยกเลิกการจำกัดค่า role ใน app_users ให้ใช้รหัสบทบาทที่ร้านสร้างเองได้ (เช่น custom-xxxx)
-- สิทธิ์ของแต่ละบทบาทเก็บใน shop_settings.config คีย์ rolePermissions (ต้องรัน Migration beta 0.3.13 ก่อน)
-- =====================================================================
ALTER TABLE app_users DROP CONSTRAINT IF EXISTS app_users_role_check;
NOTIFY pgrst, 'reload schema';


-- =====================================================================
-- Migration beta 0.3.18: รีเซ็ตร้าน 3 ระดับ (ตั้งค่า › รีเซ็ต & สำรองข้อมูลร้าน)
--   1 = ล้างข้อมูลการขาย (เก็บสินค้า/สต็อก ลูกค้า ผู้ผลิต ค่าตั้ง ผู้ใช้)
--   2 = รีเซ็ตร้าน (ล้างข้อมูลทั้งหมด เก็บค่าตั้งร้าน และผู้ใช้ที่เป็นผู้ดูแลระบบ)
--   3 = ค่าโรงงาน (ล้างทุกอย่าง แล้วสร้างแถวค่าตั้งร้านใหม่ที่ setupRequired = true)
-- p_reset_id = รหัสการรีเซ็ต (UUID จากแอป) เก็บใน shop_settings.config.shopResetId (+ shopResetAt เวลารีเซ็ต)
-- เครื่องอื่นเห็นรหัสใหม่แล้วจะล้างแคชและคิวรอซิงค์ของตัวเอง (กันบิลเก่าถูกส่งกลับขึ้นมา)
-- ใช้ได้เฉพาะผู้ที่ล็อกอินบัญชีร้านแล้ว ทำงานใน transaction เดียว (ผิดพลาด = ไม่ลบอะไรเลย)
-- ต้องรัน Migration beta 0.3.13 (คอลัมน์ config) ก่อน
-- =====================================================================
CREATE OR REPLACE FUNCTION siampos_reset_shop(p_level INTEGER, p_reset_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.role() IS DISTINCT FROM 'authenticated' THEN
    RAISE EXCEPTION 'ต้องล็อกอินบัญชีร้านก่อนรีเซ็ต';
  END IF;
  IF p_level NOT IN (1, 2, 3) THEN
    RAISE EXCEPTION 'ระดับการรีเซ็ตไม่ถูกต้อง';
  END IF;

  -- ระดับ 1: เอกสารการขายและความเคลื่อนไหวทั้งหมด (ไม่แตะยอดสต็อกและล็อตคงเหลือ)
  DELETE FROM order_items WHERE true;
  DELETE FROM customer_payments WHERE true;
  DELETE FROM billing_notes WHERE true;
  DELETE FROM tax_notes WHERE true;
  DELETE FROM tax_invoices WHERE true;
  DELETE FROM orders WHERE true;
  DELETE FROM stock_ledger WHERE true;
  DELETE FROM stock_imports WHERE true;
  DELETE FROM stock_transfers WHERE true;
  DELETE FROM stock_counts WHERE true;
  DELETE FROM sales_orders WHERE true;
  DELETE FROM lot_consumptions WHERE true;

  IF p_level = 1 THEN
    UPDATE customers SET total_spent = 0, order_count = 0, points = 0 WHERE true;
  END IF;

  -- ระดับ 2: ข้อมูลหลักทั้งหมด + ผู้ใช้ที่ไม่ใช่ผู้ดูแลระบบ
  IF p_level >= 2 THEN
    DELETE FROM product_lots WHERE true;
    DELETE FROM inventory_balances WHERE true;
    DELETE FROM warehouses WHERE true;
    DELETE FROM wholesale_rules WHERE true;
    DELETE FROM special_rules WHERE true;
    DELETE FROM products WHERE true;
    DELETE FROM categories WHERE true;
    DELETE FROM units WHERE true;
    DELETE FROM customers WHERE true;
    DELETE FROM suppliers WHERE true;
    DELETE FROM app_users WHERE role <> 'admin';
  END IF;

  -- ระดับ 3: ทุกอย่าง แล้วเริ่มค่าตั้งร้านใหม่ (แอปจะเข้าสู่ขั้นตอนสร้างร้าน)
  IF p_level = 3 THEN
    DELETE FROM app_users WHERE true;
    DELETE FROM shop_settings WHERE true;
    INSERT INTO shop_settings (id, config, updated_at)
    VALUES ('default', jsonb_build_object('shopResetId', p_reset_id, 'shopResetAt', NOW(), 'setupRequired', true), NOW());
  ELSE
    INSERT INTO shop_settings (id, config, updated_at)
    VALUES ('default', jsonb_build_object('shopResetId', p_reset_id, 'shopResetAt', NOW()), NOW())
    ON CONFLICT (id) DO UPDATE
      SET config = COALESCE(shop_settings.config, '{}'::jsonb) || jsonb_build_object('shopResetId', p_reset_id, 'shopResetAt', NOW()),
          updated_at = NOW();
  END IF;

  RETURN jsonb_build_object('level', p_level, 'reset_id', p_reset_id);
END;
$$;

REVOKE ALL ON FUNCTION siampos_reset_shop(INTEGER, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION siampos_reset_shop(INTEGER, TEXT) TO authenticated;
NOTIFY pgrst, 'reload schema';


-- =====================================================================
-- Migration beta 0.3.20 (ส่วนที่ 1): แก้ siampos_apply_lot_deltas
-- เวอร์ชัน beta 0.3.7 ใช้ตัวแปรชื่อ l ซ้ำกับ alias l ในคำสั่ง INSERT ... SELECT ของ lot_consumptions
-- PostgreSQL จะแจ้ง "column reference l is ambiguous" ทุกครั้ง ทำให้ create_order / void_order ล้มเหลว
-- =====================================================================
CREATE OR REPLACE FUNCTION siampos_apply_lot_deltas(p_lots JSONB)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
  v_lot JSONB;
  r JSONB;
BEGIN
  FOR v_lot IN SELECT * FROM jsonb_array_elements(COALESCE(p_lots, '[]'::jsonb)) LOOP
    r := v_lot->'row';
    UPDATE product_lots
      SET remaining_qty = remaining_qty + COALESCE((v_lot->>'delta')::numeric, 0),
          lot_number = COALESCE(r->>'lot_number', lot_number),
          expiry_date = COALESCE(NULLIF(r->>'expiry_date', '')::date, expiry_date),
          updated_at = NOW()
      WHERE id = r->>'id';
    IF NOT FOUND THEN
      INSERT INTO product_lots (id, product_id, product_name, lot_number, expiry_date, received_qty, remaining_qty, cost_price, received_at, reference_doc, updated_at)
      VALUES (
        r->>'id', r->>'product_id', r->>'product_name', COALESCE(r->>'lot_number', '-'),
        NULLIF(r->>'expiry_date', '')::date,
        COALESCE((r->>'received_qty')::numeric, 0), COALESCE((r->>'remaining_qty')::numeric, 0),
        COALESCE((r->>'cost_price')::numeric, 0), COALESCE((r->>'received_at')::timestamptz, NOW()),
        r->>'reference_doc', NOW()
      )
      ON CONFLICT (id) DO NOTHING;
    END IF;
  END LOOP;

  -- beta 0.3.7: บันทึกประวัติการตัดล็อตลง lot_consumptions เพื่อให้ยกเลิกบิลข้ามเครื่องแล้วคืนเข้าล็อตเดิมได้
  INSERT INTO lot_consumptions (id, reference_doc, product_id, consumed, created_at, updated_at)
  SELECT
    (COALESCE(NULLIF(l->>'reference_doc', ''), l->'row'->>'reference_doc')) || ':' || (l->'row'->>'product_id'),
    COALESCE(NULLIF(l->>'reference_doc', ''), l->'row'->>'reference_doc'),
    l->'row'->>'product_id',
    jsonb_agg(jsonb_build_object('lot_id', l->'row'->>'id', 'qty', -((l->>'delta')::numeric))),
    NOW(),
    NOW()
  FROM jsonb_array_elements(COALESCE(p_lots, '[]'::jsonb)) l
  WHERE COALESCE((l->>'delta')::numeric, 0) < 0
    AND COALESCE(NULLIF(l->>'reference_doc', ''), NULLIF(l->'row'->>'reference_doc', '')) IS NOT NULL
  GROUP BY COALESCE(NULLIF(l->>'reference_doc', ''), l->'row'->>'reference_doc'), l->'row'->>'product_id'
  ON CONFLICT (id) DO UPDATE
    SET consumed = EXCLUDED.consumed,
        updated_at = NOW();
END;
$$;

-- =====================================================================
-- Migration beta 0.3.20 (ส่วนที่ 2): create_order ปิดใบสั่งขายในบิลเดียวกัน
-- ฟังก์ชันล่าสุดย้ายไปอยู่ใน Migration beta 0.3.23 ด้านล่าง (เพิ่มสาขาที่ขาย)
-- =====================================================================


-- =====================================================================
-- Migration beta 0.3.23: หลายสาขาใช้ฐานข้อมูลเดียวกัน
-- บันทึกรหัสสาขาที่ออกบิล / ใบกำกับภาษี / ใบลดหนี้-เพิ่มหนี้ (รหัสสาขาตั้งต่อเครื่องในแอป)
-- รันทั้งส่วนนี้ (รวม create_order เวอร์ชันล่าสุด ที่ปิดใบสั่งขายในบิลเดียวกันด้วย)
-- =====================================================================
ALTER TABLE orders ADD COLUMN IF NOT EXISTS branch_code VARCHAR(5);
ALTER TABLE tax_invoices ADD COLUMN IF NOT EXISTS seller_branch VARCHAR(5);
ALTER TABLE tax_notes ADD COLUMN IF NOT EXISTS seller_branch VARCHAR(5);
CREATE INDEX IF NOT EXISTS idx_orders_branch_created ON orders (branch_code, created_at);

CREATE OR REPLACE FUNCTION create_order(
  p_order JSONB,
  p_deductions JSONB DEFAULT '[]'::jsonb,
  p_ledger JSONB DEFAULT '[]'::jsonb,
  p_lots JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB LANGUAGE plpgsql AS $$
DECLARE
  v_id UUID := (p_order->>'id')::uuid;
  v_number TEXT := p_order->>'order_number';
  v_customer UUID;
  v_inserted UUID;
  v_existing TEXT;
  v_stock NUMERIC;
  v_balances JSONB := '{}'::jsonb;
  d JSONB;
BEGIN
  -- ส่งซ้ำ (ซิงค์คิวซ้ำ): ไม่ทำอะไรเพิ่ม
  SELECT order_number INTO v_existing FROM orders WHERE id = v_id;
  IF FOUND THEN
    RETURN jsonb_build_object('status', 'duplicate', 'order_number', v_existing);
  END IF;

  -- เลขที่บิลชนกับบิลอื่น (เช่น ล้างข้อมูลเครื่องแล้วเลขรันเริ่มใหม่): ต่อท้ายด้วยส่วนหนึ่งของ id
  IF EXISTS (SELECT 1 FROM orders WHERE order_number = v_number) THEN
    v_number := v_number || '-' || UPPER(SUBSTR(REPLACE(v_id::text, '-', ''), 1, 4));
  END IF;

  SELECT id INTO v_customer FROM customers WHERE id::text = p_order->>'customer_id';

  INSERT INTO orders (
    id, order_number, customer_id, customer_name, pricing_mode, subtotal, wholesale_savings, bill_discount,
    tax_amount, grand_total, total_cost, payment_method, payments, cash_received, change_amount, status,
    note, items, credit_due_date, created_by_name, created_at, branch_code
  ) VALUES (
    v_id, v_number, v_customer, COALESCE(p_order->>'customer_name', 'ลูกค้าทั่วไป'),
    COALESCE(p_order->>'pricing_mode', 'auto'),
    COALESCE((p_order->>'subtotal')::numeric, 0), COALESCE((p_order->>'wholesale_savings')::numeric, 0),
    COALESCE((p_order->>'bill_discount')::numeric, 0), COALESCE((p_order->>'tax_amount')::numeric, 0),
    COALESCE((p_order->>'grand_total')::numeric, 0), COALESCE((p_order->>'total_cost')::numeric, 0),
    COALESCE(p_order->>'payment_method', 'cash'), COALESCE(p_order->'payments', '[]'::jsonb),
    COALESCE((p_order->>'cash_received')::numeric, 0), COALESCE((p_order->>'change_amount')::numeric, 0),
    'completed', p_order->>'note', COALESCE(p_order->'items', '[]'::jsonb),
    NULLIF(p_order->>'credit_due_date', '')::timestamptz, p_order->>'created_by_name',
    COALESCE((p_order->>'created_at')::timestamptz, NOW()),
    NULLIF(p_order->>'branch_code', '')
  )
  ON CONFLICT (id) DO NOTHING
  RETURNING id INTO v_inserted;

  IF v_inserted IS NULL THEN
    RETURN jsonb_build_object('status', 'duplicate', 'order_number', v_number);
  END IF;

  -- ตัดสต็อกจากยอดบนฐานข้อมูล (ไม่ใช้ยอดที่แคชในเครื่อง) ยอมให้ติดลบ
  FOR d IN SELECT * FROM jsonb_array_elements(COALESCE(p_deductions, '[]'::jsonb)) LOOP
    UPDATE products
      SET stock = stock - COALESCE((d->>'qty')::numeric, 0), updated_at = NOW()
      WHERE id::text = d->>'product_id'
      RETURNING stock INTO v_stock;
    IF FOUND THEN
      v_balances := v_balances || jsonb_build_object(d->>'product_id', v_stock);
    END IF;
  END LOOP;

  PERFORM siampos_insert_ledger(p_ledger, v_balances, v_number);
  PERFORM siampos_apply_lot_deltas(p_lots);
  IF v_number <> (p_order->>'order_number') THEN
    UPDATE lot_consumptions
      SET id = v_number || ':' || product_id,
          reference_doc = v_number,
          updated_at = NOW()
      WHERE reference_doc = (p_order->>'order_number');
  END IF;

  -- beta 0.3.20: ปิดใบสั่งขาย (จองสินค้า) ที่เปิดเข้าตะกร้าใน transaction เดียวกับบิล
  -- (เดิมแอปปิดแยกหลังบันทึกบิล ถ้าเน็ตหลุดตรงกลาง ใบสั่งขายจะค้างสถานะจองทั้งที่ขายไปแล้ว)
  IF COALESCE(p_order->'sales_order'->>'id', '') <> '' THEN
    UPDATE sales_orders
      SET status = 'fulfilled',
          order_number = v_number,
          fulfilled_by_name = COALESCE(p_order->'sales_order'->>'fulfilled_by_name', p_order->>'created_by_name'),
          fulfilled_at = COALESCE((p_order->>'created_at')::timestamptz, NOW()),
          updated_at = NOW()
      WHERE id = p_order->'sales_order'->>'id' AND status = 'reserved';
  END IF;

  RETURN jsonb_build_object('status', 'created', 'order_number', v_number, 'balances', v_balances);
END;
$$;
NOTIFY pgrst, 'reload schema';


-- =====================================================================
-- Migration beta 0.3.24: ปรับสต็อกแบบ "ยอดเปลี่ยนแปลง" (delta) ส่งซ้ำได้ + รองรับออฟไลน์
-- เดิมการปรับสต็อก/ตรวจนับ/แก้สินค้าเขียนยอดสต็อกแบบทับค่า ถ้าเครื่องอื่นขายไประหว่างนั้น ยอดขายจะหาย
-- p_ref = รหัสการปรับครั้งนั้น (สร้างในแอป) ส่งซ้ำ (ซิงค์คิวซ้ำ) จะไม่ปรับซ้ำ
-- p_changes = [{ product_id, delta, cost_price? }] / ยอมให้สต็อกติดลบเหมือนการขาย
-- =====================================================================
CREATE TABLE IF NOT EXISTS stock_adjustment_refs (
  id TEXT PRIMARY KEY,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
ALTER TABLE stock_adjustment_refs ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Authenticated access to stock_adjustment_refs" ON stock_adjustment_refs;
CREATE POLICY "Authenticated access to stock_adjustment_refs" ON stock_adjustment_refs
  FOR ALL TO authenticated USING (true) WITH CHECK (true);

CREATE OR REPLACE FUNCTION siampos_adjust_stock(p_ref TEXT, p_changes JSONB)
RETURNS JSONB LANGUAGE plpgsql AS $$
DECLARE
  c JSONB;
  v_stock NUMERIC;
  v_balances JSONB := '{}'::jsonb;
  v_inserted TEXT;
BEGIN
  INSERT INTO stock_adjustment_refs (id) VALUES (p_ref)
  ON CONFLICT (id) DO NOTHING
  RETURNING id INTO v_inserted;
  IF v_inserted IS NULL THEN
    RETURN jsonb_build_object('status', 'duplicate');
  END IF;

  FOR c IN SELECT * FROM jsonb_array_elements(COALESCE(p_changes, '[]'::jsonb)) LOOP
    UPDATE products
      SET stock = stock + COALESCE((c->>'delta')::numeric, 0),
          cost_price = COALESCE(NULLIF(c->>'cost_price', '')::numeric, cost_price),
          updated_at = NOW()
      WHERE id::text = c->>'product_id'
      RETURNING stock INTO v_stock;
    IF FOUND THEN
      v_balances := v_balances || jsonb_build_object(c->>'product_id', v_stock);
    END IF;
  END LOOP;

  RETURN jsonb_build_object('status', 'applied', 'balances', v_balances);
END;
$$;

REVOKE EXECUTE ON FUNCTION siampos_adjust_stock(TEXT, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION siampos_adjust_stock(TEXT, JSONB) TO authenticated;
NOTIFY pgrst, 'reload schema';

-- =====================================================================
-- Migration beta 0.3.27: ล็อตแยกตามคลัง
-- product_lots.warehouse_id (ล็อตเดิม = หน้าร้าน 'wh-front') และ siampos_apply_lot_deltas บันทึกคลังของล็อตใหม่
-- ยังไม่รัน: แอปส่งล็อตโดยตัดคอลัมน์ warehouse_id ออก (ล็อตบนฐานข้อมูลถือว่าอยู่หน้าร้านทั้งหมด)
-- =====================================================================
ALTER TABLE product_lots ADD COLUMN IF NOT EXISTS warehouse_id TEXT NOT NULL DEFAULT 'wh-front';
CREATE INDEX IF NOT EXISTS idx_product_lots_warehouse ON product_lots (product_id, warehouse_id);

CREATE OR REPLACE FUNCTION siampos_apply_lot_deltas(p_lots JSONB)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
  v_lot JSONB;
  r JSONB;
BEGIN
  FOR v_lot IN SELECT * FROM jsonb_array_elements(COALESCE(p_lots, '[]'::jsonb)) LOOP
    r := v_lot->'row';
    UPDATE product_lots
      SET remaining_qty = remaining_qty + COALESCE((v_lot->>'delta')::numeric, 0),
          lot_number = COALESCE(r->>'lot_number', lot_number),
          expiry_date = COALESCE(NULLIF(r->>'expiry_date', '')::date, expiry_date),
          updated_at = NOW()
      WHERE id = r->>'id';
    IF NOT FOUND THEN
      INSERT INTO product_lots (id, product_id, product_name, lot_number, expiry_date, received_qty, remaining_qty, cost_price, received_at, reference_doc, warehouse_id, updated_at)
      VALUES (
        r->>'id', r->>'product_id', r->>'product_name', COALESCE(r->>'lot_number', '-'),
        NULLIF(r->>'expiry_date', '')::date,
        COALESCE((r->>'received_qty')::numeric, 0), COALESCE((r->>'remaining_qty')::numeric, 0),
        COALESCE((r->>'cost_price')::numeric, 0), COALESCE((r->>'received_at')::timestamptz, NOW()),
        r->>'reference_doc', COALESCE(NULLIF(r->>'warehouse_id', ''), 'wh-front'), NOW()
      )
      ON CONFLICT (id) DO NOTHING;
    END IF;
  END LOOP;

  -- beta 0.3.7: บันทึกประวัติการตัดล็อตลง lot_consumptions เพื่อให้ยกเลิกบิลข้ามเครื่องแล้วคืนเข้าล็อตเดิมได้
  INSERT INTO lot_consumptions (id, reference_doc, product_id, consumed, created_at, updated_at)
  SELECT
    (COALESCE(NULLIF(l->>'reference_doc', ''), l->'row'->>'reference_doc')) || ':' || (l->'row'->>'product_id'),
    COALESCE(NULLIF(l->>'reference_doc', ''), l->'row'->>'reference_doc'),
    l->'row'->>'product_id',
    jsonb_agg(jsonb_build_object('lot_id', l->'row'->>'id', 'qty', -((l->>'delta')::numeric))),
    NOW(),
    NOW()
  FROM jsonb_array_elements(COALESCE(p_lots, '[]'::jsonb)) l
  WHERE COALESCE((l->>'delta')::numeric, 0) < 0
    AND COALESCE(NULLIF(l->>'reference_doc', ''), NULLIF(l->'row'->>'reference_doc', '')) IS NOT NULL
  GROUP BY COALESCE(NULLIF(l->>'reference_doc', ''), l->'row'->>'reference_doc'), l->'row'->>'product_id'
  ON CONFLICT (id) DO UPDATE
    SET consumed = EXCLUDED.consumed,
        updated_at = NOW();
END;
$$;

NOTIFY pgrst, 'reload schema';


-- =====================================================================
-- Migration beta 0.5.0: ระบบสาขา รอบ 1 (บัญชีรายคน + Owner + เลือกสาขา)
-- - branches        = รายชื่อสาขา (code 5 หลักเป็นรหัสหลัก แก้ไม่ได้) สำนักงานใหญ่มี is_headquarters
-- - staff_profiles  = โปรไฟล์ของบัญชี Supabase Auth แต่ละคน (is_owner = เจ้าของร้าน เห็น/จัดการทุกสาขา)
-- - branch_members  = บัญชี × สาขา × บทบาท ('admin' = ผู้ดูแลสาขา, 'staff' = พนักงาน)
-- แอปอ่านผ่านฟังก์ชัน SECURITY DEFINER / สร้างบัญชี-ตั้งรหัสผ่าน-ปิดบัญชีผ่าน Edge Function staff-admin
-- รอบ 1 ข้อมูลร้านทั้งหมดยังเป็นของสำนักงานใหญ่ (แยกข้อมูลตามสาขาในรอบ 2)
-- =====================================================================
CREATE TABLE IF NOT EXISTS branches (
  code TEXT PRIMARY KEY CHECK (code ~ '^[0-9]{5}$'),
  name TEXT NOT NULL DEFAULT '',
  address TEXT NOT NULL DEFAULT '',
  phone TEXT NOT NULL DEFAULT '',
  is_headquarters BOOLEAN NOT NULL DEFAULT FALSE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_branches_one_hq ON branches (is_headquarters) WHERE is_headquarters;

CREATE TABLE IF NOT EXISTS staff_profiles (
  user_id UUID PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  email TEXT NOT NULL DEFAULT '',
  display_name TEXT NOT NULL DEFAULT '',
  is_owner BOOLEAN NOT NULL DEFAULT FALSE,
  disabled BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_staff_profiles_email ON staff_profiles (lower(email));

CREATE TABLE IF NOT EXISTS branch_members (
  user_id UUID NOT NULL REFERENCES staff_profiles (user_id) ON DELETE CASCADE,
  branch_code TEXT NOT NULL REFERENCES branches (code) ON DELETE CASCADE,
  role TEXT NOT NULL DEFAULT 'staff' CHECK (role IN ('admin', 'staff')),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  PRIMARY KEY (user_id, branch_code)
);
CREATE INDEX IF NOT EXISTS idx_branch_members_branch ON branch_members (branch_code);

-- RLS: อ่านรายชื่อสาขาได้เมื่อล็อกอิน / โปรไฟล์และสมาชิกอ่านได้เฉพาะของตัวเอง / เขียนผ่านฟังก์ชันหรือ service role เท่านั้น
ALTER TABLE branches ENABLE ROW LEVEL SECURITY;
ALTER TABLE staff_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE branch_members ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Authenticated read branches" ON branches;
CREATE POLICY "Authenticated read branches" ON branches FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS "Read own staff profile" ON staff_profiles;
CREATE POLICY "Read own staff profile" ON staff_profiles FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS "Read own branch memberships" ON branch_members;
CREATE POLICY "Read own branch memberships" ON branch_members FOR SELECT TO authenticated USING (user_id = auth.uid());

-- สร้างสำนักงานใหญ่จากค่าตั้งร้าน (ครั้งแรกเท่านั้น)
INSERT INTO branches (code, name, address, phone, is_headquarters)
SELECT
  CASE WHEN COALESCE(s.shop_branch, '') ~ '^[0-9]{5}$' THEN s.shop_branch ELSE '00000' END,
  COALESCE(NULLIF(s.shop_name, ''), 'สำนักงานใหญ่'),
  COALESCE(s.shop_address, ''),
  COALESCE(s.shop_phone, ''),
  TRUE
FROM shop_settings s
WHERE s.id = 'default' AND NOT EXISTS (SELECT 1 FROM branches WHERE is_headquarters)
ON CONFLICT (code) DO NOTHING;
INSERT INTO branches (code, name, is_headquarters)
SELECT '00000', 'สำนักงานใหญ่', TRUE
WHERE NOT EXISTS (SELECT 1 FROM branches WHERE is_headquarters)
ON CONFLICT (code) DO NOTHING;

-- สาขาที่เคยตั้งไว้ในค่าตั้งร้าน (beta 0.3.26, shop_settings.config.branches)
DO $mig$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'shop_settings' AND column_name = 'config') THEN
    EXECUTE $q$
      INSERT INTO branches (code, name, address, phone)
      SELECT lpad(regexp_replace(b->>'code', '\D', '', 'g'), 5, '0'),
             COALESCE(NULLIF(b->>'name', ''), 'สาขา ' || lpad(regexp_replace(b->>'code', '\D', '', 'g'), 5, '0')),
             COALESCE(b->>'address', ''), COALESCE(b->>'phone', '')
      FROM shop_settings s,
           jsonb_array_elements(CASE WHEN jsonb_typeof(s.config->'branches') = 'array' THEN s.config->'branches' ELSE '[]'::jsonb END) b
      WHERE s.id = 'default' AND regexp_replace(COALESCE(b->>'code', ''), '\D', '', 'g') ~ '^[0-9]{1,5}$'
      ON CONFLICT (code) DO NOTHING
    $q$;
  END IF;
END
$mig$;

-- ตัวช่วยตรวจสิทธิ์ (ใช้ซ้ำในรอบ 3 ทำ RLS ตามสาขา)
CREATE OR REPLACE FUNCTION siampos_is_owner()
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM staff_profiles WHERE user_id = auth.uid() AND is_owner AND NOT disabled);
$$;

-- บทบาทของบัญชีที่ล็อกอินในสาขา: 'owner' | 'admin' | 'staff' | NULL (ไม่มีสิทธิ์)
CREATE OR REPLACE FUNCTION siampos_branch_role(p_branch_code TEXT)
RETURNS TEXT LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT CASE
    WHEN siampos_is_owner() THEN 'owner'
    ELSE (
      SELECT m.role FROM branch_members m
      JOIN staff_profiles p ON p.user_id = m.user_id AND NOT p.disabled
      JOIN branches b ON b.code = m.branch_code AND b.is_active
      WHERE m.user_id = auth.uid() AND m.branch_code = p_branch_code
    )
  END;
$$;

-- สิทธิ์ของบัญชีที่ล็อกอินอยู่: โปรไฟล์ + สาขาที่เข้าได้ (Owner = ทุกสาขา) + ร้านมี Owner แล้วหรือยัง
CREATE OR REPLACE FUNCTION siampos_my_access()
RETURNS JSONB LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_profile staff_profiles;
  v_branches JSONB;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'ต้องล็อกอินก่อน';
  END IF;
  SELECT * INTO v_profile FROM staff_profiles WHERE user_id = v_uid;
  IF v_profile.user_id IS NOT NULL AND v_profile.is_owner AND NOT v_profile.disabled THEN
    SELECT COALESCE(jsonb_agg(to_jsonb(b) || jsonb_build_object('role', 'owner') ORDER BY b.is_headquarters DESC, b.code), '[]'::jsonb)
      INTO v_branches FROM branches b;
  ELSIF v_profile.user_id IS NOT NULL AND NOT v_profile.disabled THEN
    SELECT COALESCE(jsonb_agg(to_jsonb(b) || jsonb_build_object('role', m.role) ORDER BY b.is_headquarters DESC, b.code), '[]'::jsonb)
      INTO v_branches
      FROM branch_members m JOIN branches b ON b.code = m.branch_code AND b.is_active
      WHERE m.user_id = v_uid;
  ELSE
    v_branches := '[]'::jsonb;
  END IF;
  RETURN jsonb_build_object(
    'user_id', v_uid,
    'email', COALESCE(v_profile.email, ''),
    'display_name', COALESCE(v_profile.display_name, ''),
    'has_profile', v_profile.user_id IS NOT NULL,
    'is_owner', COALESCE(v_profile.is_owner AND NOT v_profile.disabled, FALSE),
    'disabled', COALESCE(v_profile.disabled, FALSE),
    'owner_exists', EXISTS (SELECT 1 FROM staff_profiles WHERE is_owner),
    'branches', v_branches
  );
END;
$$;

-- ตั้งบัญชีที่ล็อกอินอยู่เป็น Owner (ได้ครั้งเดียว ตอนร้านยังไม่มี Owner — บัญชีร้านเดิมกดยืนยันหลังอัปเดต)
CREATE OR REPLACE FUNCTION siampos_claim_owner(p_display_name TEXT DEFAULT '')
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_email TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'ต้องล็อกอินก่อน';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('siampos_claim_owner'));
  IF EXISTS (SELECT 1 FROM staff_profiles WHERE is_owner) THEN
    RAISE EXCEPTION 'ร้านนี้มีเจ้าของร้าน (Owner) แล้ว';
  END IF;
  SELECT email INTO v_email FROM auth.users WHERE id = v_uid;
  INSERT INTO staff_profiles (user_id, email, display_name, is_owner)
  VALUES (v_uid, COALESCE(v_email, ''), COALESCE(NULLIF(trim(p_display_name), ''), 'เจ้าของร้าน'), TRUE)
  ON CONFLICT (user_id) DO UPDATE SET is_owner = TRUE, disabled = FALSE, updated_at = NOW();
  RETURN siampos_my_access();
END;
$$;

-- เพิ่ม/แก้สาขา (Owner เท่านั้น) — รหัสสาขาแก้ไม่ได้ / ปิดสำนักงานใหญ่ไม่ได้
CREATE OR REPLACE FUNCTION siampos_save_branch(p_branch JSONB)
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_code TEXT := COALESCE(p_branch->>'code', '');
  v_row branches;
BEGIN
  IF NOT siampos_is_owner() THEN
    RAISE EXCEPTION 'เฉพาะเจ้าของร้าน (Owner) เท่านั้นที่จัดการสาขาได้';
  END IF;
  IF v_code !~ '^[0-9]{5}$' THEN
    RAISE EXCEPTION 'รหัสสาขาต้องเป็นตัวเลข 5 หลัก';
  END IF;
  IF COALESCE(trim(p_branch->>'name'), '') = '' THEN
    RAISE EXCEPTION 'กรุณาระบุชื่อสาขา';
  END IF;
  IF (p_branch->>'is_active') = 'false' AND EXISTS (SELECT 1 FROM branches WHERE code = v_code AND is_headquarters) THEN
    RAISE EXCEPTION 'ปิดใช้สำนักงานใหญ่ไม่ได้';
  END IF;
  IF COALESCE((p_branch->>'is_new')::boolean, FALSE) AND EXISTS (SELECT 1 FROM branches WHERE code = v_code) THEN
    RAISE EXCEPTION 'รหัสสาขา % มีอยู่แล้ว', v_code;
  END IF;
  INSERT INTO branches (code, name, address, phone, is_active)
  VALUES (
    v_code,
    trim(p_branch->>'name'),
    COALESCE(trim(p_branch->>'address'), ''),
    COALESCE(trim(p_branch->>'phone'), ''),
    COALESCE((p_branch->>'is_active')::boolean, TRUE)
  )
  ON CONFLICT (code) DO UPDATE SET
    name = EXCLUDED.name,
    address = EXCLUDED.address,
    phone = EXCLUDED.phone,
    is_active = EXCLUDED.is_active,
    updated_at = NOW()
  RETURNING * INTO v_row;
  RETURN to_jsonb(v_row);
END;
$$;

-- รายชื่อบัญชี (Owner + p_branch_code ว่าง = ทุกบัญชี / ระบุสาขา = บัญชีของสาขานั้น ต้องเป็น Owner หรือผู้ดูแลสาขา)
-- คืนหนึ่งแถวต่อบัญชี พร้อมสาขาที่สังกัดทั้งหมด (memberships)
CREATE OR REPLACE FUNCTION siampos_list_members(p_branch_code TEXT DEFAULT NULL)
RETURNS JSONB LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_owner BOOLEAN := siampos_is_owner();
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'ต้องล็อกอินก่อน';
  END IF;
  IF NOT v_owner AND (p_branch_code IS NULL OR siampos_branch_role(p_branch_code) IS DISTINCT FROM 'admin') THEN
    RAISE EXCEPTION 'ไม่มีสิทธิ์ดูบัญชีของสาขานี้';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'user_id', p.user_id,
      'email', p.email,
      'display_name', p.display_name,
      'is_owner', p.is_owner,
      'disabled', p.disabled,
      'created_at', p.created_at,
      'memberships', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('branch_code', m.branch_code, 'role', m.role) ORDER BY m.branch_code)
        FROM branch_members m WHERE m.user_id = p.user_id
      ), '[]'::jsonb)
    ) ORDER BY p.is_owner DESC, p.display_name, p.email)
    FROM staff_profiles p
    WHERE (p_branch_code IS NULL AND v_owner)
       OR EXISTS (SELECT 1 FROM branch_members m WHERE m.user_id = p.user_id AND m.branch_code = p_branch_code)
  ), '[]'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION siampos_is_owner() FROM PUBLIC;
REVOKE ALL ON FUNCTION siampos_branch_role(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION siampos_my_access() FROM PUBLIC;
REVOKE ALL ON FUNCTION siampos_claim_owner(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION siampos_save_branch(JSONB) FROM PUBLIC;
REVOKE ALL ON FUNCTION siampos_list_members(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION siampos_is_owner() TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_branch_role(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_my_access() TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_claim_owner(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_save_branch(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_list_members(TEXT) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- =====================================================================
-- Migration beta 0.5.1: ระบบสาขา รอบ 2A — แยกข้อมูลทุกตารางตามสาขา
-- !! กด "สำรองทั้งร้าน" (ตั้งค่า › รีเซ็ต & สำรองข้อมูลร้าน) ก่อนรัน !!
-- - ทุกตารางข้อมูลร้านมีคอลัมน์ branch_id (= branches.code) ข้อมูลเดิมทั้งหมด = สำนักงานใหญ่
-- - ค่าเริ่มต้นของ branch_id = siampos_current_branch() (สาขาที่ RPC ตั้งไว้ในคำสั่งนั้น ไม่มี = สำนักงานใหญ่)
--   แอปเวอร์ชันเก่าจึงยังใช้งานได้และเขียนข้อมูลเข้าสำนักงานใหญ่ตามเดิม
-- - เลขที่เอกสาร/SKU/รหัสลูกค้า ห้ามซ้ำเฉพาะในสาขาเดียวกัน
-- - categories, units, suppliers, warehouses, shop_settings ใช้ Primary Key (branch_id, id) — id ตายตัว (เช่น 'default', 'wh-front') ซ้ำข้ามสาขาได้
-- - ตารางอื่นใช้ id ไม่ซ้ำอยู่แล้ว (UUID / สุ่ม) และมี trigger กันย้ายแถวข้ามสาขา
-- - RPC รายสาขา: create_order_branch, void_order_branch, siampos_adjust_stock_branch, siampos_reset_shop_branch
-- =====================================================================

-- สาขาสำนักงานใหญ่ (ไม่มี = '00000')
CREATE OR REPLACE FUNCTION siampos_hq_branch()
RETURNS TEXT LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT COALESCE((SELECT code FROM branches WHERE is_headquarters LIMIT 1), '00000');
$$;

-- สาขาของคำสั่งปัจจุบัน: ตั้งด้วย siampos_use_branch() ใน RPC รายสาขา ไม่ได้ตั้ง = สำนักงานใหญ่
CREATE OR REPLACE FUNCTION siampos_current_branch()
RETURNS TEXT LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT COALESCE(NULLIF(current_setting('siampos.branch_id', true), ''), siampos_hq_branch());
$$;

-- ห้ามใส่ SECURITY DEFINER / SET search_path: ค่าที่ set_config ต้องคงอยู่หลังฟังก์ชันจบจนจบ transaction
CREATE OR REPLACE FUNCTION siampos_use_branch(p_branch_id TEXT)
RETURNS TEXT LANGUAGE plpgsql AS $$
DECLARE
  v_branch TEXT := COALESCE(NULLIF(p_branch_id, ''), siampos_hq_branch());
BEGIN
  IF NOT EXISTS (SELECT 1 FROM branches WHERE code = v_branch) THEN
    RAISE EXCEPTION 'ไม่พบสาขา %', v_branch;
  END IF;
  PERFORM set_config('siampos.branch_id', v_branch, true);
  RETURN v_branch;
END;
$$;

-- กันแก้ข้อมูลข้ามสาขา (เช่น upsert id ที่เป็นของสาขาอื่น)
CREATE OR REPLACE FUNCTION siampos_guard_branch_id()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.branch_id IS DISTINCT FROM OLD.branch_id THEN
    RAISE EXCEPTION 'ข้อมูลนี้เป็นของสาขา % แก้จากสาขา % ไม่ได้', OLD.branch_id, NEW.branch_id;
  END IF;
  RETURN NEW;
END;
$$;

DO $mig$
DECLARE
  t TEXT;
  v_hq TEXT := siampos_hq_branch();
  v_tables TEXT[] := ARRAY[
    'categories', 'units', 'products', 'customers', 'orders', 'order_items', 'customer_payments',
    'billing_notes', 'stock_ledger', 'tax_invoices', 'tax_notes', 'app_users', 'stock_counts',
    'product_lots', 'lot_consumptions', 'warehouses', 'inventory_balances', 'stock_transfers',
    'sales_orders', 'suppliers', 'stock_imports', 'wholesale_rules', 'special_rules', 'shop_settings'
  ];
BEGIN
  FOREACH t IN ARRAY v_tables LOOP
    EXECUTE format('ALTER TABLE %I ADD COLUMN IF NOT EXISTS branch_id TEXT', t);
    EXECUTE format('UPDATE %I SET branch_id = %L WHERE branch_id IS NULL', t, v_hq);
    EXECUTE format('ALTER TABLE %I ALTER COLUMN branch_id SET DEFAULT siampos_current_branch()', t);
    EXECUTE format('ALTER TABLE %I ALTER COLUMN branch_id SET NOT NULL', t);
    EXECUTE format('CREATE INDEX IF NOT EXISTS %I ON %I (branch_id)', 'idx_' || t || '_branch', t);
    EXECUTE format('DROP TRIGGER IF EXISTS siampos_guard_branch ON %I', t);
    EXECUTE format('CREATE TRIGGER siampos_guard_branch BEFORE UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION siampos_guard_branch_id()', t);
  END LOOP;
END
$mig$;

-- "ห้ามซ้ำ" → "ห้ามซ้ำในสาขา"
DO $mig$
DECLARE
  pair TEXT[];
  c RECORD;
  v_pairs TEXT[][] := ARRAY[
    ARRAY['products', 'sku'],
    ARRAY['customers', 'code'],
    ARRAY['orders', 'order_number'],
    ARRAY['customer_payments', 'receipt_number'],
    ARRAY['billing_notes', 'billing_number'],
    ARRAY['tax_invoices', 'invoice_number'],
    ARRAY['tax_notes', 'note_number'],
    ARRAY['stock_counts', 'count_number'],
    ARRAY['stock_imports', 'import_number']
  ];
BEGIN
  FOREACH pair SLICE 1 IN ARRAY v_pairs LOOP
    FOR c IN
      SELECT con.conname
      FROM pg_constraint con
      JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = con.conkey[1]
      WHERE con.conrelid = pair[1]::regclass AND con.contype = 'u'
        AND array_length(con.conkey, 1) = 1 AND a.attname = pair[2]
    LOOP
      EXECUTE format('ALTER TABLE %I DROP CONSTRAINT %I', pair[1], c.conname);
    END LOOP;
    EXECUTE format('CREATE UNIQUE INDEX IF NOT EXISTS %I ON %I (branch_id, %I)',
      'uq_' || pair[1] || '_branch_' || pair[2], pair[1], pair[2]);
  END LOOP;
END
$mig$;

-- Primary Key (branch_id, id) ของตารางที่มี id ตายตัว (ลบ FK products.category_id → categories ไปด้วย)
DO $mig$
DECLARE
  t TEXT;
  v_pk TEXT;
  v_cols TEXT[];
BEGIN
  FOREACH t IN ARRAY ARRAY['categories', 'units', 'suppliers', 'warehouses', 'shop_settings'] LOOP
    SELECT con.conname, array_agg(a.attname::text ORDER BY a.attname)
      INTO v_pk, v_cols
      FROM pg_constraint con
      JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = ANY (con.conkey)
      WHERE con.conrelid = t::regclass AND con.contype = 'p'
      GROUP BY con.conname;
    IF v_pk IS NOT NULL AND v_cols = ARRAY['branch_id', 'id'] THEN
      CONTINUE;
    END IF;
    IF v_pk IS NOT NULL THEN
      EXECUTE format('ALTER TABLE %I DROP CONSTRAINT %I CASCADE', t, v_pk);
    END IF;
    EXECUTE format('ALTER TABLE %I ADD PRIMARY KEY (branch_id, id)', t);
  END LOOP;
END
$mig$;
CREATE INDEX IF NOT EXISTS idx_products_category ON products (branch_id, category_id);

-- ---------------------------------------------------------------------
-- RPC รายสาขา (ห่อฟังก์ชันเดิม: ตั้งสาขาของคำสั่งก่อน แถวที่สร้างภายในจึงได้ branch_id ของสาขานั้น)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION create_order_branch(
  p_branch_id TEXT,
  p_order JSONB,
  p_deductions JSONB DEFAULT '[]'::jsonb,
  p_ledger JSONB DEFAULT '[]'::jsonb,
  p_lots JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB LANGUAGE plpgsql AS $$
DECLARE
  v_branch TEXT := siampos_use_branch(p_branch_id);
  v_existing TEXT;
BEGIN
  SELECT branch_id INTO v_existing FROM orders WHERE id = (p_order->>'id')::uuid;
  IF v_existing IS NOT NULL AND v_existing <> v_branch THEN
    RAISE EXCEPTION 'บิลนี้เป็นของสาขา %', v_existing;
  END IF;
  RETURN create_order(p_order, p_deductions, p_ledger, p_lots);
END;
$$;

CREATE OR REPLACE FUNCTION void_order_branch(
  p_branch_id TEXT,
  p_order_id UUID DEFAULT NULL,
  p_order_number TEXT DEFAULT NULL,
  p_restores JSONB DEFAULT '[]'::jsonb,
  p_ledger JSONB DEFAULT '[]'::jsonb,
  p_lots JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB LANGUAGE plpgsql AS $$
DECLARE
  v_branch TEXT := siampos_use_branch(p_branch_id);
  v_id UUID;
BEGIN
  -- เลขที่บิลซ้ำข้ามสาขาได้: หาบิลเฉพาะในสาขานี้
  SELECT id INTO v_id FROM orders
    WHERE branch_id = v_branch
      AND ((p_order_id IS NOT NULL AND id = p_order_id) OR (p_order_id IS NULL AND order_number = p_order_number))
    LIMIT 1;
  IF v_id IS NULL THEN
    RETURN jsonb_build_object('status', 'not_found');
  END IF;
  RETURN void_order(v_id, NULL, p_restores, p_ledger, p_lots);
END;
$$;

CREATE OR REPLACE FUNCTION siampos_adjust_stock_branch(p_branch_id TEXT, p_ref TEXT, p_changes JSONB)
RETURNS JSONB LANGUAGE plpgsql AS $$
DECLARE
  v_branch TEXT := siampos_use_branch(p_branch_id);
BEGIN
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(COALESCE(p_changes, '[]'::jsonb)) c
    JOIN products p ON p.id::text = c->>'product_id'
    WHERE p.branch_id <> v_branch
  ) THEN
    RAISE EXCEPTION 'มีสินค้าที่ไม่ได้อยู่ในสาขา %', v_branch;
  END IF;
  -- รหัสกันส่งซ้ำ: สาขาอื่นนอกจากสำนักงานใหญ่ใส่รหัสสาขานำหน้า (เลขที่เอกสารซ้ำข้ามสาขาได้)
  RETURN siampos_adjust_stock(
    CASE WHEN v_branch = siampos_hq_branch() THEN p_ref ELSE v_branch || ':' || p_ref END,
    p_changes
  );
END;
$$;

-- รีเซ็ตเฉพาะสาขา (siampos_reset_shop เดิมไม่มีพารามิเตอร์สาขา = สำนักงานใหญ่)
CREATE OR REPLACE FUNCTION siampos_reset_shop(p_level INTEGER, p_reset_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_branch TEXT := siampos_current_branch();
BEGIN
  IF auth.role() IS DISTINCT FROM 'authenticated' THEN
    RAISE EXCEPTION 'ต้องล็อกอินบัญชีร้านก่อนรีเซ็ต';
  END IF;
  IF p_level NOT IN (1, 2, 3) THEN
    RAISE EXCEPTION 'ระดับการรีเซ็ตไม่ถูกต้อง';
  END IF;

  -- ระดับ 1: เอกสารการขายและความเคลื่อนไหวทั้งหมดของสาขา (ไม่แตะยอดสต็อกและล็อตคงเหลือ)
  DELETE FROM order_items WHERE branch_id = v_branch;
  DELETE FROM customer_payments WHERE branch_id = v_branch;
  DELETE FROM billing_notes WHERE branch_id = v_branch;
  DELETE FROM tax_notes WHERE branch_id = v_branch;
  DELETE FROM tax_invoices WHERE branch_id = v_branch;
  DELETE FROM orders WHERE branch_id = v_branch;
  DELETE FROM stock_ledger WHERE branch_id = v_branch;
  DELETE FROM stock_imports WHERE branch_id = v_branch;
  DELETE FROM stock_transfers WHERE branch_id = v_branch;
  DELETE FROM stock_counts WHERE branch_id = v_branch;
  DELETE FROM sales_orders WHERE branch_id = v_branch;
  DELETE FROM lot_consumptions WHERE branch_id = v_branch;

  IF p_level = 1 THEN
    UPDATE customers SET total_spent = 0, order_count = 0, points = 0 WHERE branch_id = v_branch;
  END IF;

  -- ระดับ 2: ข้อมูลหลักทั้งหมดของสาขา + ผู้ใช้ที่ไม่ใช่ผู้ดูแลระบบ
  IF p_level >= 2 THEN
    DELETE FROM product_lots WHERE branch_id = v_branch;
    DELETE FROM inventory_balances WHERE branch_id = v_branch;
    DELETE FROM warehouses WHERE branch_id = v_branch;
    DELETE FROM wholesale_rules WHERE branch_id = v_branch;
    DELETE FROM special_rules WHERE branch_id = v_branch;
    DELETE FROM products WHERE branch_id = v_branch;
    DELETE FROM categories WHERE branch_id = v_branch;
    DELETE FROM units WHERE branch_id = v_branch;
    DELETE FROM customers WHERE branch_id = v_branch;
    DELETE FROM suppliers WHERE branch_id = v_branch;
    DELETE FROM app_users WHERE branch_id = v_branch AND role <> 'admin';
  END IF;

  -- ระดับ 3: ทุกอย่างของสาขา แล้วเริ่มค่าตั้งร้านของสาขาใหม่ (แอปจะเข้าสู่ขั้นตอนสร้างร้าน)
  IF p_level = 3 THEN
    DELETE FROM app_users WHERE branch_id = v_branch;
    DELETE FROM shop_settings WHERE branch_id = v_branch;
    INSERT INTO shop_settings (branch_id, id, config, updated_at)
    VALUES (v_branch, 'default', jsonb_build_object('shopResetId', p_reset_id, 'shopResetAt', NOW(), 'setupRequired', true), NOW());
  ELSE
    INSERT INTO shop_settings (branch_id, id, config, updated_at)
    VALUES (v_branch, 'default', jsonb_build_object('shopResetId', p_reset_id, 'shopResetAt', NOW()), NOW())
    ON CONFLICT (branch_id, id) DO UPDATE
      SET config = COALESCE(shop_settings.config, '{}'::jsonb) || jsonb_build_object('shopResetId', p_reset_id, 'shopResetAt', NOW()),
          updated_at = NOW();
  END IF;

  RETURN jsonb_build_object('level', p_level, 'reset_id', p_reset_id, 'branch_id', v_branch);
END;
$$;

CREATE OR REPLACE FUNCTION siampos_reset_shop_branch(p_branch_id TEXT, p_level INTEGER, p_reset_id TEXT)
RETURNS JSONB LANGUAGE plpgsql AS $$
BEGIN
  PERFORM siampos_use_branch(p_branch_id);
  RETURN siampos_reset_shop(p_level, p_reset_id);
END;
$$;

-- แอปใช้ตรวจว่ารัน Migration นี้แล้ว
CREATE OR REPLACE FUNCTION siampos_branch_data_ready()
RETURNS BOOLEAN LANGUAGE sql STABLE AS $$ SELECT TRUE $$;

REVOKE ALL ON FUNCTION siampos_use_branch(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION create_order_branch(TEXT, JSONB, JSONB, JSONB, JSONB) FROM PUBLIC;
REVOKE ALL ON FUNCTION void_order_branch(TEXT, UUID, TEXT, JSONB, JSONB, JSONB) FROM PUBLIC;
REVOKE ALL ON FUNCTION siampos_adjust_stock_branch(TEXT, TEXT, JSONB) FROM PUBLIC;
REVOKE ALL ON FUNCTION siampos_reset_shop(INTEGER, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION siampos_reset_shop_branch(TEXT, INTEGER, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION siampos_use_branch(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION create_order_branch(TEXT, JSONB, JSONB, JSONB, JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION void_order_branch(TEXT, UUID, TEXT, JSONB, JSONB, JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_adjust_stock_branch(TEXT, TEXT, JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_reset_shop(INTEGER, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_reset_shop_branch(TEXT, INTEGER, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_branch_data_ready() TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_current_branch() TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_hq_branch() TO authenticated;

NOTIFY pgrst, 'reload schema';

-- =====================================================================
-- Migration beta 0.5.2: ระบบสาขา รอบ 2B — ข้อมูลเริ่มต้นของสาขาใหม่ (คัดลอกจากสาขาอื่น / เริ่มใหม่)
-- siampos_init_branch_data(p_target, p_source, p_options) — เฉพาะ Owner, transaction เดียว (ผิดพลาด = ไม่สร้างอะไรเลย)
-- p_source ว่าง = เริ่มใหม่ (แถวค่าตั้งร้าน setupRequired = true → แอปเข้าขั้นตอนสร้างร้าน)
-- p_options (เมื่อคัดลอก): { settings, catalog, products, rules, suppliers, warehouses, customers, users } = true/false
--   products ต้องมี catalog (หมวดหมู่ + หน่วย) / rules ต้องมี products
-- ไม่คัดลอก: สต็อก (เริ่ม 0) ล็อต บิล เอกสาร ยอดค้าง ประวัติสต็อก
-- สาขาปลายทางต้องยังไม่มีสินค้า ลูกค้า หรือบิล
-- =====================================================================
CREATE OR REPLACE FUNCTION siampos_init_branch_data(p_target TEXT, p_source TEXT DEFAULT NULL, p_options JSONB DEFAULT '{}'::jsonb)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_opt JSONB := COALESCE(p_options, '{}'::jsonb);
  v_settings BOOLEAN := COALESCE((v_opt->>'settings')::boolean, FALSE);
  v_products BOOLEAN := COALESCE((v_opt->>'products')::boolean, FALSE);
  v_rules BOOLEAN := COALESCE((v_opt->>'rules')::boolean, FALSE) AND COALESCE((v_opt->>'products')::boolean, FALSE);
  v_catalog BOOLEAN := COALESCE((v_opt->>'catalog')::boolean, FALSE) OR COALESCE((v_opt->>'products')::boolean, FALSE);
  v_suppliers BOOLEAN := COALESCE((v_opt->>'suppliers')::boolean, FALSE);
  v_warehouses BOOLEAN := COALESCE((v_opt->>'warehouses')::boolean, FALSE);
  v_customers BOOLEAN := COALESCE((v_opt->>'customers')::boolean, FALSE);
  v_users BOOLEAN := COALESCE((v_opt->>'users')::boolean, FALSE);
  v_target branches;
  v_now TIMESTAMPTZ := NOW();
  v_map JSONB := '{}'::jsonb;
  v_counts JSONB := '{}'::jsonb;
  v_n INTEGER;
  v_hq_name TEXT;
  -- ค่าตั้งที่เป็นของสาขาต้นทางเท่านั้น
  v_drop_keys TEXT[] := ARRAY['shopResetId', 'shopResetAt', 'setupRequired'];
BEGIN
  IF NOT siampos_is_owner() THEN
    RAISE EXCEPTION 'เฉพาะเจ้าของร้าน (Owner) เท่านั้นที่ตั้งข้อมูลเริ่มต้นของสาขาได้';
  END IF;
  SELECT * INTO v_target FROM branches WHERE code = p_target;
  IF v_target.code IS NULL THEN
    RAISE EXCEPTION 'ไม่พบสาขา %', p_target;
  END IF;
  IF NULLIF(p_source, '') IS NOT NULL THEN
    IF p_source = p_target THEN
      RAISE EXCEPTION 'สาขาต้นทางกับปลายทางต้องไม่ใช่สาขาเดียวกัน';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM branches WHERE code = p_source) THEN
      RAISE EXCEPTION 'ไม่พบสาขาต้นทาง %', p_source;
    END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM products WHERE branch_id = p_target)
     OR EXISTS (SELECT 1 FROM customers WHERE branch_id = p_target)
     OR EXISTS (SELECT 1 FROM orders WHERE branch_id = p_target) THEN
    RAISE EXCEPTION 'สาขา % มีข้อมูลแล้ว ตั้งข้อมูลเริ่มต้นได้เฉพาะสาขาที่ยังว่าง', p_target;
  END IF;

  -- ---------------- เริ่มใหม่ (ว่างเปล่า) ----------------
  IF NULLIF(p_source, '') IS NULL THEN
    SELECT shop_name INTO v_hq_name FROM shop_settings
      WHERE id = 'default' AND branch_id = siampos_hq_branch();
    DELETE FROM shop_settings WHERE branch_id = p_target;
    INSERT INTO shop_settings (branch_id, id, shop_name, shop_address, shop_phone, shop_branch, config, updated_at)
    VALUES (
      p_target, 'default',
      COALESCE(NULLIF(v_hq_name, ''), NULLIF(v_target.name, ''), 'ร้านค้า'),
      v_target.address, v_target.phone, p_target,
      jsonb_build_object('setupRequired', true),
      v_now
    );
    RETURN jsonb_build_object('mode', 'fresh', 'branch_id', p_target);
  END IF;

  -- ---------------- คัดลอกจากสาขาต้นทาง ----------------
  IF v_settings THEN
    DELETE FROM shop_settings WHERE branch_id = p_target;
    INSERT INTO shop_settings
    SELECT (jsonb_populate_record(NULL::shop_settings,
      to_jsonb(s)
        || jsonb_build_object(
          'branch_id', p_target,
          'shop_branch', p_target,
          'shop_address', COALESCE(NULLIF(v_target.address, ''), s.shop_address),
          'shop_phone', COALESCE(NULLIF(v_target.phone, ''), s.shop_phone),
          'config', COALESCE(s.config, '{}'::jsonb) - v_drop_keys,
          'created_at', v_now,
          'updated_at', v_now
        )
    )).*
    FROM shop_settings s WHERE s.branch_id = p_source;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_counts := v_counts || jsonb_build_object('shop_settings', v_n);
  END IF;

  IF v_catalog THEN
    INSERT INTO categories
    SELECT (jsonb_populate_record(NULL::categories, to_jsonb(c) || jsonb_build_object('branch_id', p_target, 'created_at', v_now))).*
    FROM categories c WHERE c.branch_id = p_source
    ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_counts := v_counts || jsonb_build_object('categories', v_n);
    INSERT INTO units
    SELECT (jsonb_populate_record(NULL::units, to_jsonb(u) || jsonb_build_object('branch_id', p_target, 'created_at', v_now))).*
    FROM units u WHERE u.branch_id = p_source
    ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_counts := v_counts || jsonb_build_object('units', v_n);
  END IF;

  IF v_suppliers THEN
    INSERT INTO suppliers
    SELECT (jsonb_populate_record(NULL::suppliers, to_jsonb(x) || jsonb_build_object('branch_id', p_target, 'created_at', v_now, 'updated_at', v_now))).*
    FROM suppliers x WHERE x.branch_id = p_source
    ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_counts := v_counts || jsonb_build_object('suppliers', v_n);
  END IF;

  IF v_warehouses THEN
    INSERT INTO warehouses
    SELECT (jsonb_populate_record(NULL::warehouses, to_jsonb(w) || jsonb_build_object('branch_id', p_target, 'created_at', v_now, 'updated_at', v_now))).*
    FROM warehouses w WHERE w.branch_id = p_source
    ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_counts := v_counts || jsonb_build_object('warehouses', v_n);
  END IF;

  IF v_products THEN
    -- id ใหม่ของสินค้าทุกตัว (id สินค้าใช้ร่วมกันทั้งฐานข้อมูล)
    SELECT COALESCE(jsonb_object_agg(p.id::text, gen_random_uuid()::text), '{}'::jsonb) INTO v_map
      FROM products p WHERE p.branch_id = p_source AND NOT COALESCE(p.is_trashed, FALSE);
    INSERT INTO products
    SELECT (jsonb_populate_record(NULL::products,
      to_jsonb(p) || jsonb_build_object(
        'id', v_map->>(p.id::text),
        'branch_id', p_target,
        'stock', 0,
        'linked_product_id', NULL,
        'created_at', v_now,
        'updated_at', v_now
      )
    )).*
    FROM products p WHERE p.branch_id = p_source AND NOT COALESCE(p.is_trashed, FALSE);
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_counts := v_counts || jsonb_build_object('products', v_n);
    -- สินค้ารอง → สินค้าหลักตัวใหม่ (สินค้าหลักอยู่ในถังขยะ = ไม่ผูก)
    UPDATE products t
      SET linked_product_id = (v_map->>(s.linked_product_id::text))::uuid
      FROM products s
      WHERE t.branch_id = p_target
        AND s.branch_id = p_source
        AND t.id::text = v_map->>(s.id::text)
        AND s.linked_product_id IS NOT NULL
        AND v_map ? (s.linked_product_id::text);
  END IF;

  IF v_rules THEN
    INSERT INTO wholesale_rules
    SELECT (jsonb_populate_record(NULL::wholesale_rules,
      to_jsonb(r) || jsonb_build_object(
        'id', CASE WHEN r.id LIKE 'ws-rule-sync-%' AND v_map ? r.product_id
                   THEN 'ws-rule-sync-' || (v_map->>r.product_id)
                   ELSE r.id || '@' || p_target END,
        'branch_id', p_target,
        'product_id', v_map->>r.product_id,
        'product_ids', COALESCE((
          SELECT jsonb_agg(v_map->>e.value) FROM jsonb_array_elements_text(COALESCE(r.product_ids, '[]'::jsonb)) e
          WHERE v_map ? e.value
        ), '[]'::jsonb),
        'created_at', v_now,
        'updated_at', v_now
      )
    )).*
    FROM wholesale_rules r
    WHERE r.branch_id = p_source
      AND ((r.product_id IS NOT NULL AND v_map ? r.product_id)
        OR EXISTS (SELECT 1 FROM jsonb_array_elements_text(COALESCE(r.product_ids, '[]'::jsonb)) e WHERE v_map ? e.value));
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_counts := v_counts || jsonb_build_object('wholesale_rules', v_n);

    INSERT INTO special_rules
    SELECT (jsonb_populate_record(NULL::special_rules,
      to_jsonb(r) || jsonb_build_object(
        'id', r.id || '@' || p_target,
        'branch_id', p_target,
        'product_id', v_map->>r.product_id,
        'product_ids', COALESCE((
          SELECT jsonb_agg(v_map->>e.value) FROM jsonb_array_elements_text(COALESCE(r.product_ids, '[]'::jsonb)) e
          WHERE v_map ? e.value
        ), '[]'::jsonb),
        'created_at', v_now,
        'updated_at', v_now
      )
    )).*
    FROM special_rules r
    WHERE r.branch_id = p_source
      AND ((r.product_id IS NOT NULL AND v_map ? r.product_id)
        OR EXISTS (SELECT 1 FROM jsonb_array_elements_text(COALESCE(r.product_ids, '[]'::jsonb)) e WHERE v_map ? e.value));
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_counts := v_counts || jsonb_build_object('special_rules', v_n);
  END IF;

  IF v_customers THEN
    INSERT INTO customers
    SELECT (jsonb_populate_record(NULL::customers,
      to_jsonb(c) || jsonb_build_object(
        'id', gen_random_uuid(),
        'branch_id', p_target,
        'total_spent', 0,
        'order_count', 0,
        'points', 0,
        'created_at', v_now,
        'updated_at', v_now
      )
    )).*
    FROM customers c WHERE c.branch_id = p_source;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_counts := v_counts || jsonb_build_object('customers', v_n);
  END IF;

  IF v_users THEN
    INSERT INTO app_users
    SELECT (jsonb_populate_record(NULL::app_users,
      to_jsonb(u) || jsonb_build_object(
        'id', 'usr-' || replace(gen_random_uuid()::text, '-', ''),
        'branch_id', p_target,
        'created_at', v_now,
        'updated_at', v_now
      )
    )).*
    FROM app_users u WHERE u.branch_id = p_source;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_counts := v_counts || jsonb_build_object('app_users', v_n);
  END IF;

  RETURN jsonb_build_object('mode', 'copy', 'branch_id', p_target, 'source', p_source, 'counts', v_counts);
END;
$$;

-- สาขายังว่างไหม (ใช้แสดงปุ่ม "ตั้งข้อมูลเริ่มต้น") — เฉพาะ Owner
CREATE OR REPLACE FUNCTION siampos_branch_is_empty(p_branch TEXT)
RETURNS BOOLEAN LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT siampos_is_owner() THEN
    RAISE EXCEPTION 'เฉพาะเจ้าของร้าน (Owner)';
  END IF;
  RETURN NOT (
    EXISTS (SELECT 1 FROM products WHERE branch_id = p_branch)
    OR EXISTS (SELECT 1 FROM customers WHERE branch_id = p_branch)
    OR EXISTS (SELECT 1 FROM orders WHERE branch_id = p_branch)
  );
END;
$$;

REVOKE ALL ON FUNCTION siampos_init_branch_data(TEXT, TEXT, JSONB) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION siampos_branch_is_empty(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION siampos_init_branch_data(TEXT, TEXT, JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION siampos_branch_is_empty(TEXT) TO authenticated;

NOTIFY pgrst, 'reload schema';
