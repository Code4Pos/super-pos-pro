/**
 * ข้อมูลเริ่มต้นของสาขาใหม่ (beta 0.5.2) — ฟังก์ชันล้วน ใช้กับโหมด Demo (ข้อมูลในเครื่อง)
 * โหมดฐานข้อมูลใช้ RPC siampos_init_branch_data ซึ่งใช้กติกาเดียวกัน:
 * - สินค้า ลูกค้า กฎราคา ผู้ใช้ PIN ได้ id ใหม่ และจับคู่ความสัมพันธ์ใหม่ (สินค้ารอง → สินค้าหลัก, กฎราคา → สินค้า)
 * - หมวดหมู่ หน่วย ผู้ผลิต คลัง ค่าตั้งร้าน ใช้ id เดิม
 * - สต็อกเริ่ม 0 / ลูกค้ายอดซื้อและแต้มเริ่ม 0 / ไม่คัดลอกสินค้าในถังขยะ ล็อต บิล เอกสาร
 */

// key ข้อมูลในเครื่อง (ชื่อเดียวกับ STORAGE_KEYS ใน posService)
export const CLONE_KEYS = {
  SHOP_SETTINGS: 'siampos_shop_settings_v1',
  CATEGORIES: 'siampos_categories_v1',
  UNITS: 'siampos_units_v1',
  PRODUCTS: 'siampos_products_v1',
  PRODUCT_META: 'siampos_product_meta_v1',
  TRASH_PRODUCTS: 'siampos_trash_products_v1',
  WHOLESALE_RULES: 'siampos_wholesale_rules_v1',
  SPECIAL_RULES: 'siampos_special_rules_v1',
  SUPPLIERS: 'siampos_suppliers_v1',
  WAREHOUSES: 'siampos_warehouses_v1',
  CUSTOMERS: 'siampos_customers_v1',
  CUSTOMER_META: 'siampos_customer_meta_v1',
  USERS: 'siampos_users_v1',
};

// รายการที่เลือกได้ตอนคัดลอก (ลำดับ = ลำดับในหน้าจอ) default = ติ๊กไว้ให้ก่อน
export const CLONE_OPTIONS = [
  { id: 'settings', label: 'ค่าตั้งร้าน', description: 'ใบเสร็จ กติกาการขาย เลขที่เอกสาร บทบาท/สิทธิ์ โลโก้', default: true },
  { id: 'catalog', label: 'หมวดหมู่และหน่วย', description: 'จำเป็นเมื่อคัดลอกสินค้า', default: true },
  { id: 'products', label: 'สินค้าและราคา', description: 'สต็อกเริ่ม 0 ไม่มีล็อต รวมหน่วยขายและสินค้าหลัก-รอง', default: true, requires: ['catalog'] },
  { id: 'rules', label: 'กฎราคาส่งและราคาพิเศษ', description: 'ต้องคัดลอกสินค้าด้วย', default: true, requires: ['products'] },
  { id: 'suppliers', label: 'ผู้ผลิต', description: '', default: true },
  { id: 'warehouses', label: 'คลังสินค้า', description: 'ยอดคงเหลือเริ่ม 0', default: true },
  { id: 'customers', label: 'ลูกค้า', description: 'ยอดซื้อ ยอดค้าง และแต้มเริ่ม 0', default: false },
  { id: 'users', label: 'ผู้ใช้ PIN', description: 'PIN เดิมใช้เข้าสาขาใหม่ได้ทันที', default: false },
];

export function defaultCloneOptions() {
  return Object.fromEntries(CLONE_OPTIONS.map((o) => [o.id, o.default]));
}

/**
 * ติ๊ก/เอาติ๊กออก พร้อมจัดการรายการที่ต้องมีคู่กัน
 * ติ๊ก = ติ๊กรายการที่ต้องมีให้ด้วย / เอาออก = เอารายการที่พึ่งพารายการนี้ออกด้วย
 */
export function toggleCloneOption(options, id, checked) {
  const next = { ...options, [id]: checked };
  const byId = Object.fromEntries(CLONE_OPTIONS.map((o) => [o.id, o]));
  if (checked) {
    const stack = [...(byId[id]?.requires || [])];
    while (stack.length) {
      const req = stack.pop();
      if (!next[req]) {
        next[req] = true;
        stack.push(...(byId[req]?.requires || []));
      }
    }
  } else {
    let changed = true;
    while (changed) {
      changed = false;
      CLONE_OPTIONS.forEach((o) => {
        if (next[o.id] && (o.requires || []).some((r) => !next[r])) {
          next[o.id] = false;
          changed = true;
        }
      });
    }
  }
  return next;
}

// ค่าตั้งที่เป็นของสาขาต้นทางเท่านั้น
const BRANCH_ONLY_SETTING_KEYS = ['shopResetId', 'shopResetAt', 'setupRequired'];

function defaultMakeId(prefix) {
  const rand =
    typeof crypto !== 'undefined' && crypto.randomUUID
      ? crypto.randomUUID()
      : `${Date.now().toString(16)}-${Math.random().toString(16).slice(2)}`;
  return prefix === 'uuid' ? rand : `${prefix}-${rand.replace(/-/g, '').slice(0, 16)}`;
}

function remapRule(rule, map, targetCode, isWholesale) {
  const productIds = (Array.isArray(rule.product_ids) ? rule.product_ids : []).filter((id) => map.has(id)).map((id) => map.get(id));
  const productId = rule.product_id && map.has(rule.product_id) ? map.get(rule.product_id) : null;
  if (!productId && productIds.length === 0) return null;
  const id =
    isWholesale && String(rule.id || '').startsWith('ws-rule-sync-') && productId
      ? `ws-rule-sync-${productId}`
      : `${rule.id}@${targetCode}`;
  return { ...rule, id, product_id: productId, product_ids: productIds };
}

/**
 * วางแผนข้อมูลของสาขาใหม่
 * source = { [CLONE_KEYS.x]: ค่าในเครื่องของสาขาต้นทาง } / target = { code, name, address, phone }
 * mode 'fresh' = เริ่มใหม่ (ค่าตั้งร้าน setupRequired = true) / 'copy' = คัดลอกตาม options
 * คืน { data: { [key]: ค่าที่จะเขียนให้สาขาใหม่ }, counts }
 */
export function planBranchClone({ mode, source = {}, options = {}, target, hqShopName = '', makeId = defaultMakeId, nowIso = new Date().toISOString() }) {
  const data = {};
  const counts = {};
  if (mode === 'fresh') {
    data[CLONE_KEYS.SHOP_SETTINGS] = {
      shopName: hqShopName || target.name || 'ร้านค้า',
      shopAddress: target.address || '',
      shopPhone: target.phone || '',
      shopBranch: target.code,
      setupRequired: true,
    };
    return { data, counts };
  }

  const opt = { ...options };
  if (opt.products) opt.catalog = true;
  if (!opt.products) opt.rules = false;

  if (opt.settings && source[CLONE_KEYS.SHOP_SETTINGS]) {
    const settings = { ...source[CLONE_KEYS.SHOP_SETTINGS] };
    BRANCH_ONLY_SETTING_KEYS.forEach((k) => delete settings[k]);
    data[CLONE_KEYS.SHOP_SETTINGS] = {
      ...settings,
      shopBranch: target.code,
      shopAddress: target.address || settings.shopAddress || '',
      shopPhone: target.phone || settings.shopPhone || '',
    };
    counts.shop_settings = 1;
  }

  if (opt.catalog) {
    data[CLONE_KEYS.CATEGORIES] = (source[CLONE_KEYS.CATEGORIES] || []).map((c) => ({ ...c }));
    data[CLONE_KEYS.UNITS] = (source[CLONE_KEYS.UNITS] || []).map((u) => ({ ...u }));
    counts.categories = data[CLONE_KEYS.CATEGORIES].filter((c) => c.id !== 'all').length;
    counts.units = data[CLONE_KEYS.UNITS].length;
  }

  if (opt.suppliers) {
    data[CLONE_KEYS.SUPPLIERS] = (source[CLONE_KEYS.SUPPLIERS] || []).map((s) => ({ ...s, created_at: nowIso, updated_at: nowIso }));
    counts.suppliers = data[CLONE_KEYS.SUPPLIERS].length;
  }

  if (opt.warehouses) {
    data[CLONE_KEYS.WAREHOUSES] = (source[CLONE_KEYS.WAREHOUSES] || []).map((w) => ({ ...w, created_at: nowIso, updated_at: nowIso }));
    counts.warehouses = data[CLONE_KEYS.WAREHOUSES].length;
  }

  const productMap = new Map();
  if (opt.products) {
    const active = (source[CLONE_KEYS.PRODUCTS] || []).filter((p) => !p.is_trashed);
    active.forEach((p) => productMap.set(p.id, makeId('uuid')));
    data[CLONE_KEYS.PRODUCTS] = active.map((p) => ({
      ...p,
      id: productMap.get(p.id),
      stock: 0,
      linked_product_id: p.linked_product_id && productMap.has(p.linked_product_id) ? productMap.get(p.linked_product_id) : null,
      created_at: nowIso,
      updated_at: nowIso,
    }));
    // ข้อมูลเสริมของสินค้าในเครื่อง (key = id หรือ SKU)
    const meta = source[CLONE_KEYS.PRODUCT_META] || {};
    const nextMeta = {};
    Object.entries(meta).forEach(([key, value]) => {
      const nextKey = productMap.get(key) || (active.some((p) => p.sku === key) ? key : null);
      if (!nextKey) return;
      const next = { ...value };
      if (next.linked_product_id) next.linked_product_id = productMap.get(next.linked_product_id) || null;
      nextMeta[nextKey] = next;
    });
    data[CLONE_KEYS.PRODUCT_META] = nextMeta;
    data[CLONE_KEYS.TRASH_PRODUCTS] = [];
    counts.products = data[CLONE_KEYS.PRODUCTS].length;
  }

  if (opt.rules) {
    data[CLONE_KEYS.WHOLESALE_RULES] = (source[CLONE_KEYS.WHOLESALE_RULES] || [])
      .map((r) => remapRule({ ...r, created_at: nowIso, updated_at: nowIso }, productMap, target.code, true))
      .filter(Boolean);
    data[CLONE_KEYS.SPECIAL_RULES] = (source[CLONE_KEYS.SPECIAL_RULES] || [])
      .map((r) => remapRule({ ...r, created_at: nowIso, updated_at: nowIso }, productMap, target.code, false))
      .filter(Boolean);
    counts.wholesale_rules = data[CLONE_KEYS.WHOLESALE_RULES].length;
    counts.special_rules = data[CLONE_KEYS.SPECIAL_RULES].length;
  }

  if (opt.customers) {
    const customerMap = new Map();
    const customers = source[CLONE_KEYS.CUSTOMERS] || [];
    customers.forEach((c) => customerMap.set(c.id, makeId('uuid')));
    data[CLONE_KEYS.CUSTOMERS] = customers.map((c) => ({
      ...c,
      id: customerMap.get(c.id),
      total_spent: 0,
      order_count: 0,
      points: 0,
      created_at: nowIso,
      updated_at: nowIso,
    }));
    const meta = source[CLONE_KEYS.CUSTOMER_META] || {};
    data[CLONE_KEYS.CUSTOMER_META] = Object.fromEntries(
      Object.entries(meta)
        .filter(([key]) => customerMap.has(key))
        .map(([key, value]) => [customerMap.get(key), { ...value }])
    );
    counts.customers = data[CLONE_KEYS.CUSTOMERS].length;
  }

  if (opt.users) {
    data[CLONE_KEYS.USERS] = (source[CLONE_KEYS.USERS] || []).map((u) => ({
      ...u,
      id: makeId('usr'),
      created_at: nowIso,
      updated_at: nowIso,
    }));
    counts.app_users = data[CLONE_KEYS.USERS].length;
  }

  return { data, counts };
}
