import React, { useState } from 'react';
import { Copy, Sparkles, X, Loader2, Database } from 'lucide-react';
import { CLONE_OPTIONS, defaultCloneOptions, toggleCloneOption } from '../../utils/branchClone';
import { branchService } from '../../services/branchService';

/**
 * ค่าเริ่มต้นของตัวเลือก "ข้อมูลเริ่มต้น" (คัดลอกจากสำนักงานใหญ่ตามรายการที่ติ๊กไว้ให้ก่อน)
 */
export function initialDataSource(branches = []) {
  const hq = branches.find((b) => b.is_headquarters) || branches[0];
  return { mode: 'copy', sourceCode: hq?.code || '', options: defaultCloneOptions() };
}

// สรุปผลการคัดลอกเป็นข้อความสั้น
export function describeInitResult(result) {
  if (!result) return '';
  if (result.mode === 'fresh') return 'ตั้งเป็นสาขาเริ่มใหม่ (เข้าสาขาครั้งแรกจะเข้าขั้นตอนสร้างร้าน)';
  const c = result.counts || {};
  const parts = [
    c.products ? `สินค้า ${c.products}` : '',
    c.categories ? `หมวด ${c.categories}` : '',
    c.customers ? `ลูกค้า ${c.customers}` : '',
    c.suppliers ? `ผู้ผลิต ${c.suppliers}` : '',
    c.app_users ? `ผู้ใช้ PIN ${c.app_users}` : '',
    c.wholesale_rules || c.special_rules ? `กฎราคา ${(c.wholesale_rules || 0) + (c.special_rules || 0)}` : '',
    c.shop_settings ? 'ค่าตั้งร้าน' : '',
  ].filter(Boolean);
  return parts.length ? `คัดลอกแล้ว: ${parts.join(' · ')}` : 'คัดลอกแล้ว (ไม่มีข้อมูลในรายการที่เลือก)';
}

/**
 * ตัวเลือกข้อมูลเริ่มต้นของสาขา: คัดลอกจากสาขา [เลือก] + ติ๊กรายการ / เริ่มใหม่ (ว่างเปล่า)
 */
export function BranchDataSourceFields({ value, onChange, sourceBranches = [] }) {
  const set = (patch) => onChange({ ...value, ...patch });
  const card = (active) =>
    `flex-1 p-2.5 rounded-xl border-2 text-left text-xs font-bold flex items-start gap-2 ${
      active ? 'border-indigo-500 bg-indigo-50 text-indigo-800' : 'border-slate-200 text-slate-600'
    }`;

  return (
    <div className="space-y-2">
      <div className="flex gap-2">
        <button type="button" onClick={() => set({ mode: 'copy' })} className={card(value.mode === 'copy')}>
          <Copy className="w-4 h-4 shrink-0 mt-0.5" />
          <span>
            คัดลอกจากสาขาอื่น
            <span className="block text-[10px] font-semibold text-slate-500">สินค้า ราคา ค่าตั้ง ตามที่เลือก</span>
          </span>
        </button>
        <button type="button" onClick={() => set({ mode: 'fresh' })} className={card(value.mode === 'fresh')}>
          <Sparkles className="w-4 h-4 shrink-0 mt-0.5" />
          <span>
            เริ่มใหม่ (ว่างเปล่า)
            <span className="block text-[10px] font-semibold text-slate-500">เข้าสาขาครั้งแรกจะเข้าขั้นตอนสร้างร้าน</span>
          </span>
        </button>
      </div>

      {value.mode === 'copy' && (
        <div className="space-y-2">
          <label className="flex items-center gap-2 text-xs font-bold text-slate-600">
            สาขาต้นทาง
            <select
              value={value.sourceCode}
              onChange={(e) => set({ sourceCode: e.target.value })}
              className="flex-1 px-2.5 py-1.5 rounded-lg border border-slate-300 text-xs font-semibold"
            >
              {sourceBranches.map((b) => (
                <option key={b.code} value={b.code}>
                  {b.code} · {b.name}
                </option>
              ))}
            </select>
          </label>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-1.5">
            {CLONE_OPTIONS.map((o) => (
              <label
                key={o.id}
                className={`flex items-start gap-2 p-2 rounded-lg border text-xs ${
                  value.options[o.id] ? 'border-indigo-200 bg-white' : 'border-slate-200 bg-slate-50'
                }`}
              >
                <input
                  type="checkbox"
                  className="w-4 h-4 mt-0.5 shrink-0"
                  checked={Boolean(value.options[o.id])}
                  onChange={(e) => set({ options: toggleCloneOption(value.options, o.id, e.target.checked) })}
                />
                <span>
                  <span className="font-bold text-slate-800">{o.label}</span>
                  {o.description && <span className="block text-[10px] text-slate-500 leading-snug">{o.description}</span>}
                </span>
              </label>
            ))}
          </div>
          <p className="text-[10px] text-slate-500">ไม่คัดลอก: สต็อก ล็อต บิล เอกสาร ยอดค้าง และประวัติสต็อก</p>
        </div>
      )}
    </div>
  );
}

/**
 * ตั้งข้อมูลเริ่มต้นให้สาขาที่สร้างไว้แล้วแต่ยังว่าง (เจ้าของร้านเท่านั้น)
 */
export function BranchInitModal({ branch, branches = [], onClose, onDone }) {
  const sourceBranches = branches.filter((b) => b.code !== branch.code);
  const [value, setValue] = useState(() => initialDataSource(sourceBranches));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  const handleRun = async () => {
    setSaving(true);
    setError('');
    try {
      const result = await branchService.initBranchData(branch.code, value);
      onDone?.(result);
    } catch (err) {
      setError(err.message);
      setSaving(false);
    }
  };

  return (
    <div className="fixed inset-0 z-[90] bg-slate-900/60 flex items-center justify-center p-3">
      <div className="w-full max-w-lg max-h-[92dvh] overflow-y-auto bg-white rounded-3xl text-slate-900">
        <div className="px-5 py-4 border-b border-slate-100 flex items-center justify-between">
          <h2 className="font-extrabold flex items-center gap-2">
            <Database className="w-5 h-5 text-indigo-600" /> ตั้งข้อมูลเริ่มต้น: {branch.name || branch.code}
          </h2>
          <button type="button" onClick={onClose} className="p-1.5 rounded-lg hover:bg-slate-100" aria-label="ปิด">
            <X className="w-4 h-4" />
          </button>
        </div>
        <div className="p-5 space-y-3">
          <BranchDataSourceFields value={value} onChange={setValue} sourceBranches={sourceBranches} />
          {error && <p className="text-xs font-bold text-rose-600">{error}</p>}
          <div className="flex gap-2">
            <button type="button" onClick={onClose} className="flex-1 py-2.5 rounded-xl border border-slate-300 text-sm font-bold">
              ยกเลิก
            </button>
            <button
              type="button"
              onClick={handleRun}
              disabled={saving || (value.mode === 'copy' && !value.sourceCode)}
              className="flex-1 py-2.5 rounded-xl bg-indigo-600 hover:bg-indigo-700 disabled:bg-slate-300 text-white text-sm font-bold flex items-center justify-center gap-1.5"
            >
              {saving && <Loader2 className="w-4 h-4 animate-spin" />}
              {value.mode === 'copy' ? 'คัดลอกข้อมูล' : 'ตั้งเป็นเริ่มใหม่'}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
