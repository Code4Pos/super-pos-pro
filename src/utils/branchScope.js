/**
 * แยกข้อมูลตามสาขา (beta 0.5.1)
 * - LocalStorage: สำนักงานใหญ่ใช้ key เดิม สาขาอื่นต่อท้าย ":<รหัสสาขา>" (ยกเว้นค่าตั้งเฉพาะเครื่อง)
 * - Supabase: ทุกคำสั่งกับตารางข้อมูลร้านกรอง/ใส่ branch_id ของสาขาที่เลือกอยู่ (เมื่อรัน Migration beta 0.5.1 แล้ว)
 * ไฟล์นี้ต้องไม่ import ไฟล์อื่นในโปรเจค (ถูกใช้โดย posService / printerService / POSContext)
 */

export const CURRENT_BRANCH_KEY = 'siampos_current_branch_v1';
// ผลตรวจว่าฐานข้อมูลรัน Migration beta 0.5.1 แล้ว (ค่าเฉพาะเครื่อง ใช้ตอนออฟไลน์)
export const BRANCH_SCHEMA_KEY = 'siampos_branch_schema_v1';

// key ที่เป็นของเครื่อง ไม่แยกตามสาขา
const DEVICE_LEVEL_KEYS = new Set([
  'siampos_device_v1',
  'siampos_server_config_v1',
  CURRENT_BRANCH_KEY,
  'siampos_branch_access_v1',
  'siampos_demo_branches_v1',
  BRANCH_SCHEMA_KEY,
  'siampos_printer_settings_v2',
  'siampos_active_tab_v1',
]);

// ตารางข้อมูลร้านที่มีคอลัมน์ branch_id
export const BRANCH_SCOPED_TABLES = new Set([
  'categories', 'units', 'products', 'customers', 'orders', 'order_items', 'customer_payments',
  'billing_notes', 'stock_ledger', 'tax_invoices', 'tax_notes', 'app_users', 'stock_counts',
  'product_lots', 'lot_consumptions', 'warehouses', 'inventory_balances', 'stock_transfers',
  'sales_orders', 'suppliers', 'stock_imports', 'wholesale_rules', 'special_rules', 'shop_settings',
]);

function readJson(key) {
  try {
    const raw = localStorage.getItem(key);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

// สาขาที่เลือกอยู่ในเครื่องนี้ (null = ยังไม่ได้ใช้ระบบสาขา)
export function getActiveBranch() {
  const saved = readJson(CURRENT_BRANCH_KEY);
  return saved?.code ? saved : null;
}

// สาขาที่เลือกเป็นสาขาอื่น (ไม่ใช่สำนักงานใหญ่) = ข้อมูลในเครื่องแยก key
export function isNonHeadquartersBranch() {
  const branch = getActiveBranch();
  return Boolean(branch && !branch.is_headquarters);
}

/**
 * key LocalStorage ของสาขาที่เลือกอยู่
 * สำนักงานใหญ่ / ยังไม่เลือกสาขา = key เดิม (เครื่องเดิมไม่ต้องย้ายข้อมูล)
 */
export function scopedStorageKey(key) {
  if (DEVICE_LEVEL_KEYS.has(key)) return key;
  const branch = getActiveBranch();
  if (!branch || branch.is_headquarters) return key;
  return `${key}:${branch.code}`;
}

export function getBranchSchemaReady() {
  return readJson(BRANCH_SCHEMA_KEY)?.ready === true;
}

export function setBranchSchemaReady(ready) {
  try {
    localStorage.setItem(BRANCH_SCHEMA_KEY, JSON.stringify({ ready: Boolean(ready), checked_at: new Date().toISOString() }));
  } catch {
    // ignore storage errors
  }
}

/**
 * รหัสสาขาที่ใช้กรองข้อมูลบนฐานข้อมูล
 * null = ยังไม่รัน Migration beta 0.5.1 หรือยังไม่ได้เลือกสาขา (ทำงานแบบเดิม ไม่กรอง)
 */
export function getDataBranchId() {
  if (!getBranchSchemaReady()) return null;
  return getActiveBranch()?.code || null;
}

function withBranch(rows, branchId) {
  if (Array.isArray(rows)) return rows.map((row) => ({ ...row, branch_id: branchId }));
  return { ...rows, branch_id: branchId };
}

/**
 * ห่อ Supabase client: ตารางข้อมูลร้าน = กรอง branch_id ทุกการอ่าน/แก้/ลบ และใส่ branch_id ทุกการเพิ่ม
 * getBranchId() คืน null = ไม่กรอง (ทำงานแบบเดิม)
 */
export function createBranchScopedClient(client, getBranchId = getDataBranchId) {
  if (!client) return client;
  return new Proxy(client, {
    get(target, prop) {
      if (prop === 'from') {
        return (table) => {
          const builder = target.from(table);
          const branchId = getBranchId();
          if (!branchId || !BRANCH_SCOPED_TABLES.has(table)) return builder;
          return {
            select: (...args) => builder.select(...args).eq('branch_id', branchId),
            insert: (rows, options) => builder.insert(withBranch(rows, branchId), options),
            upsert: (rows, options) => builder.upsert(withBranch(rows, branchId), options),
            update: (patch, options) => {
              const { branch_id: _ignored, ...rest } = patch || {};
              return builder.update(rest, options).eq('branch_id', branchId);
            },
            delete: (options) => builder.delete(options).eq('branch_id', branchId),
          };
        };
      }
      const value = Reflect.get(target, prop);
      return typeof value === 'function' ? value.bind(target) : value;
    },
  });
}
