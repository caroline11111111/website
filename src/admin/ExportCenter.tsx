import React, { useState } from 'react';
import { supabase } from './lib/supabase';
import { downloadXlsx } from './exportXlsx';

type Props = { permissions: string[]; isOwner: boolean };
type Report = { key: string; title: string; department: string; description: string; permission: string[]; table: string; columns: string; rpc?: string; filename: string; sheet: string };
const REPORTS: Report[] = [
 { key:'orders',title:'Orders Register',department:'Accounting & Administration',description:'Order numbers, dates, payment and order status, currency and totals. Customer names, phone numbers and delivery addresses are excluded.',permission:['orders.view','payments.review'],table:'orders',columns:'order_number,created_at,order_status,payment_status,currency_code,subtotal_amount,shipping_fee_amount,total_amount',rpc:'export_accounting_orders',filename:'orders-register',sheet:'Orders' },
 { key:'order_items',title:'Order Line Items',department:'Accounting & Warehouse',description:'Product-level quantities, unit prices and line totals for order reconciliation and picking.',permission:['orders.view','shipments.manage','payments.review'],table:'order_items',columns:'order_id,product_name,brand_name,variant_snapshot,quantity,unit_price,line_total,currency_code,created_at',filename:'order-line-items',sheet:'Order Items' },
 { key:'payments',title:'Payment Proof Register',department:'Accounting',description:'Payment submission number, expected amount, currency, review status and review date. Does not export receipt files or storage paths.',permission:['payments.review'],table:'payment_proofs',columns:'order_id,submission_number,original_filename,mime_type,file_size,expected_amount,currency_code,review_status,reviewed_at,review_note,created_at',filename:'payment-proof-register',sheet:'Payment Proofs' },
 { key:'refunds',title:'Refund Register',department:'Accounting',description:'Refund amounts, currency, method, status, reason and external reference.',permission:['refunds.view','refunds.manage'],table:'order_refunds',columns:'order_id,amount,currency_code,status,method,reason,external_reference,processed_at,created_at,updated_at',filename:'refund-register',sheet:'Refunds' },
 { key:'customers',title:'Customer Directory',department:'Administration',description:'Customer contact and language details. Handle personal information securely.',permission:['customers.view'],table:'profiles',columns:'id,display_name,phone,whatsapp,preferred_language,created_at',filename:'customer-directory',sheet:'Customers' },
 { key:'products',title:'Product Catalogue',department:'Administration & Warehouse',description:'Product SKU, brand/category references, condition, price, publishing and archive status.',permission:['products.view','inventory.view','inventory.adjust'],table:'products',columns:'name,sku,brand_id,category_id,condition,color,price_myr,is_published,is_archived,created_at,updated_at',filename:'product-catalogue',sheet:'Products' },
 { key:'variants',title:'Variant Stock List',department:'Warehouse',description:'Variant names, SKUs, on-hand stock and reserved stock.',permission:['products.view','inventory.view','inventory.adjust'],table:'product_variants',columns:'product_id,product:products!product_variants_product_id_fkey(name,sku),variant_name,variant_value,sku,price_myr,stock_quantity,reserved_quantity,is_active,created_at,updated_at',filename:'variant-stock-list',sheet:'Variants' },
 { key:'movements',title:'Inventory Movements',department:'Warehouse & Administration',description:'Stock-in, adjustment, reservation, release and consumption history.',permission:['inventory.view','inventory.adjust','inventory.release'],table:'inventory_movements',columns:'created_at,movement_type,product_id,variant_id,order_id,reservation_id,quantity_change,reason,cancellation_request_id',filename:'inventory-movements',sheet:'Movements' },
 { key:'reservations',title:'Inventory Reservations',department:'Warehouse',description:'Reserved quantities, reservation status, deadline and release details.',permission:['inventory.view','inventory.release'],table:'inventory_reservations',columns:'order_id,order_item_id,product_id,variant_id,quantity,status,reserved_at,original_deadline_at,current_deadline_at,deadline_stage,released_at,consumed_at,released_by,release_reason',filename:'inventory-reservations',sheet:'Reservations' },
 { key:'shipments',title:'Shipment Register',department:'Warehouse & Administration',description:'Shipment number, carrier, tracking number, shipment status and dispatch/delivery dates.',permission:['orders.view','shipments.manage'],table:'shipments',columns:'order_id,order:orders!shipments_order_id_fkey(order_number),shipment_number,carrier_name,tracking_number,tracking_url,shipment_status,shipped_at,delivered_at,created_at,updated_at',filename:'shipment-register',sheet:'Shipments' },
 { key:'shipment_items',title:'Shipment Items',department:'Warehouse',description:'Quantities dispatched against individual order lines.',permission:['orders.view','shipments.manage'],table:'shipment_items',columns:'shipment_id,shipment:shipments!shipment_items_shipment_id_fkey(shipment_number,order_id,order:orders!shipments_order_id_fkey(order_number)),order_item:order_items!shipment_items_order_item_id_fkey(product_name,brand_name,variant_snapshot),quantity,created_at',filename:'shipment-items',sheet:'Shipment Items' },
 { key:'audit',title:'Admin Activity Log',department:'Administration',description:'Administrative action, target, reason and timestamp. Actor IDs are included for traceability.',permission:['audit_logs.view'],table:'admin_audit_logs',columns:'created_at,actor_user_id,action,target_type,target_id,reason',filename:'admin-activity-log',sheet:'Activity Log' }
];
const hasPermission = (permissions: string[], isOwner: boolean, required: string[]) => isOwner || required.some(code => permissions.includes(code));
const isoBound = (date: string, end = false) => { const d = new Date(date + 'T00:00:00'); if (end) d.setDate(d.getDate() + 1); return d.toISOString(); };

export const ExportCenter: React.FC<Props> = ({ permissions, isOwner }) => {
 const [fromDate,setFromDate] = useState('');
 const [toDate,setToDate] = useState('');
 const [busy,setBusy] = useState<string|null>(null);
 const [message,setMessage] = useState('');
 const [error,setError] = useState('');
 const available = REPORTS.filter(report => hasPermission(permissions,isOwner,report.permission));
 const exportReport = async (report: Report) => {
  setBusy(report.key); setMessage(''); setError('');
  try {
   let rows: Record<string,unknown>[] = []; const pageSize = 1000;
   for (let offset = 0; ; offset += pageSize) {
    let query: any = report.rpc
     ? supabase.rpc(report.rpc,{p_from:fromDate?isoBound(fromDate):null,p_to:toDate?isoBound(toDate,true):null})
     : supabase.from(report.table).select(report.columns);
    query = report.rpc
     ? query.order('created_at',{ascending:true}).order('order_number',{ascending:true}).range(offset,offset+pageSize-1)
     : query.order('created_at',{ascending:true}).order('id',{ascending:true}).range(offset,offset+pageSize-1);
    if (!report.rpc && fromDate) query = query.gte('created_at',isoBound(fromDate));
    if (!report.rpc && toDate) query = query.lt('created_at',isoBound(toDate,true));
    const {data,error:queryError} = await query;
    if (queryError) throw queryError;
    const page = (data || []) as Record<string,unknown>[];
    rows = rows.concat(page);
    if (page.length < pageSize) break;
    if (rows.length > 50000) throw new Error('This export exceeds 50,000 rows. Please narrow the date range and export again.');
   }
   if (!rows.length) throw new Error('No records matched the selected date range.');
   const exportRows = rows.map(row => {
    const {order,shipment,order_item,product,...base} = row as Record<string,any>;
    if (report.key === 'shipments') return {...base,order_number:order?.order_number||''};
    if (report.key === 'variants') return {...base,product_name:product?.name||'',product_sku:product?.sku||''};
    if (report.key === 'shipment_items') return {...base,shipment_number:shipment?.shipment_number||'',order_number:shipment?.order?.order_number||'',product_name:order_item?.product_name||'',brand_name:order_item?.brand_name||'',variant_snapshot:order_item?.variant_snapshot||null};
    return row;
   });
   const datePart = new Date().toISOString().slice(0,10);
   downloadXlsx(report.sheet,exportRows,report.filename+'-'+datePart+'.xlsx');
   setMessage(report.title+': '+rows.length.toLocaleString()+' rows exported successfully.');
  } catch (e) {
   setError((e as Error)?.message || 'Export failed. Please try again.');
  } finally { setBusy(null); }
 };
 return <section className="space-y-5">
  <div><h2 className="text-lg font-semibold">Data Export Center</h2><p className="text-sm text-slate-600 mt-1">Download permission-controlled Excel workbooks for accounting, administration and warehouse operations.</p></div>
  <div className="rounded-xl border bg-amber-50 border-amber-200 p-4 text-sm text-amber-900"><strong>Data protection:</strong> Exports may contain customer contact, order and financial information. Store downloaded files in approved company locations and share only with authorised staff.</div>
  <div className="rounded-xl border bg-white p-4 space-y-3"><h3 className="font-semibold">Date range</h3><p className="text-xs text-slate-500">Filters records by their creation date. Leave both fields empty to export all accessible records.</p><div className="grid gap-3 sm:grid-cols-2"><label className="grid gap-1 text-xs text-slate-600">From date<input type="date" value={fromDate} onChange={e=>setFromDate(e.target.value)} className="border rounded-lg px-3 py-2 text-sm"/></label><label className="grid gap-1 text-xs text-slate-600">To date<input type="date" value={toDate} min={fromDate||undefined} onChange={e=>setToDate(e.target.value)} className="border rounded-lg px-3 py-2 text-sm"/></label></div><div className="flex gap-3 items-center"><button type="button" onClick={()=>{setFromDate('');setToDate('');}} className="text-sm underline">Clear dates</button><span className="text-xs text-slate-500">Excel format (.xlsx)</span></div></div>
  {error&&<p role="alert" className="text-sm text-red-700 bg-red-50 border border-red-200 rounded-lg p-3">{error}</p>}
  {message&&<p role="status" className="text-sm text-emerald-700 bg-emerald-50 border border-emerald-200 rounded-lg p-3">{message}</p>}
  {['Accounting','Administration','Warehouse'].map(department=>{const items=available.filter(r=>r.department.toLowerCase().includes(department.toLowerCase()));if(!items.length)return null;return <div key={department} className="space-y-3"><h3 className="font-semibold">{department}</h3><div className="grid gap-3 md:grid-cols-2">{items.map(report=><article key={report.key} className="rounded-xl border bg-white p-4 flex flex-col gap-3"><div><h4 className="font-medium">{report.title}</h4><p className="text-xs text-slate-500 mt-1">{report.description}</p></div><div className="mt-auto flex items-center justify-between gap-3"><span className="text-xs text-slate-500">{report.table}</span><button type="button" disabled={!!busy} onClick={()=>void exportReport(report)} className="rounded-lg bg-slate-900 text-white px-3 py-2 text-xs disabled:opacity-50">{busy===report.key?'Preparing…':'Export Excel'}</button></div></article>)}</div></div>;})}
  {available.length===0&&<p className="rounded-xl border bg-white p-5 text-sm text-slate-500">Your account does not have permission to export any available dataset.</p>}
 </section>;
};
export default ExportCenter;
