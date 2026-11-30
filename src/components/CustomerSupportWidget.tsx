import React,{useEffect,useState} from 'react';
import {supabase} from '../lib/supabase';
import {useLanguage} from '../context/LanguageContext';

type FaqItem={id:string;label_en:string;label_zh:string;answer_en:string;answer_zh:string};
type ChatConfig={enabled:boolean;launcher_icon:string;launcher_bg:string;launcher_color:string;launcher_label_en:string;launcher_label_zh:string;title_en:string;title_zh:string;subtitle_en:string;subtitle_zh:string;greeting_en:string;greeting_zh:string;fallback_en:string;fallback_zh:string;faqs:FaqItem[]};
const DEFAULT_FAQS:FaqItem[]=[
 {id:'authenticity',label_en:'Authenticity & Guarantee',label_zh:'商品真伪与保证',answer_en:'Our products go through our stated authenticity and quality-check process. Please contact our team if you need details about a specific item.',answer_zh:'我们的商品会按照店铺既定的真伪与品质检查流程处理。如需了解某件商品的具体鉴定资料，请联系人工客服。'},
 {id:'condition',label_en:'Product Condition',label_zh:'商品成色',answer_en:'Each listing describes the item condition and visible signs of wear. Please review the product photos and description, or contact us for additional details.',answer_zh:'每件商品页面都会说明实际成色及可见使用痕迹。请查看商品照片和描述；如需更多细节，请联系人工客服。'},
 {id:'payment',label_en:'Payment Methods',label_zh:'付款方式',answer_en:'Please contact our team through WhatsApp to receive the current bank transfer instructions for your selected currency.',answer_zh:'请通过 WhatsApp 联系客服，获取你所选货币对应的最新银行转账资料。'},
 {id:'shipping',label_en:'Shipping & Delivery',label_zh:'运输与配送',answer_en:'We provide local and international shipping where available. Shipping fees and delivery estimates depend on the destination and parcel details. Contact us for a quotation.',answer_zh:'我们视目的地提供马来西亚本地及国际运输服务。运费和预计配送时间会根据目的地及包裹资料而定，请联系客服获取报价。'},
 {id:'returns',label_en:'Return & Refund',label_zh:'退货与退款',answer_en:'Return and refund requests are reviewed according to our store policy. Please contact our team before sending any item back.',answer_zh:'退货与退款申请会按照店铺政策审核。请在寄回任何商品之前先联系人工客服。'},
 {id:'international',label_en:'International Orders',label_zh:'国际订单',answer_en:'International delivery availability, shipping fees and any import duties depend on the destination country. Please contact us with your location for assistance.',answer_zh:'国际配送范围、运费及可能产生的进口税费取决于目的地国家。请告知客服你的所在地，以便进一步协助。'}
];
const DEFAULT_CONFIG:ChatConfig={enabled:true,launcher_icon:'💬',launcher_bg:'#1f2937',launcher_color:'#ffffff',launcher_label_en:'Help',launcher_label_zh:'客服',title_en:'Customer Support',title_zh:'客服中心',subtitle_en:'Choose a topic to get an instant answer.',subtitle_zh:'请选择你想了解的问题。',greeting_en:'Hello! Welcome to our store. How can we help you today?',greeting_zh:'你好！欢迎来到我们的商店。请问有什么可以帮你？',fallback_en:'Could not find the answer you need? Our team can help you personally.',fallback_zh:'没有找到你需要的答案？欢迎联系人工客服。',faqs:DEFAULT_FAQS};
const normalize=(raw:any):ChatConfig=>({...DEFAULT_CONFIG,...raw,faqs:Array.isArray(raw?.faqs)?raw.faqs:DEFAULT_FAQS});
export function CustomerSupportWidget(){
 const {language}=useLanguage();const zh=language==='zh';
 const[config,setConfig]=useState<ChatConfig>(DEFAULT_CONFIG);const[phone,setPhone]=useState('+601158892234');const[open,setOpen]=useState(false);const[selected,setSelected]=useState<FaqItem|null>(null);const[loading,setLoading]=useState(true);
 useEffect(()=>{let alive=true;Promise.all([
  supabase.from('site_settings').select('setting_value').eq('setting_key','storefront_chatbot_settings').maybeSingle(),
  supabase.from('site_settings').select('setting_value').eq('setting_key','whatsapp_support_phone').maybeSingle()
 ]).then(([chat,wa])=>{if(!alive)return;if(chat.data?.setting_value)setConfig(normalize(chat.data.setting_value));const value=(wa.data?.setting_value as {phone?:string}|null)?.phone;if(value)setPhone(value);setLoading(false);});return()=>{alive=false;};},[]);
 useEffect(()=>{const channel=supabase.channel('storefront-chatbot-settings').on('postgres_changes',{event:'*',schema:'public',table:'site_settings',filter:'setting_key=eq.storefront_chatbot_settings'},payload=>{const next=(payload.new as any)?.setting_value;if(next)setConfig(normalize(next));}).subscribe();return()=>{void supabase.removeChannel(channel);};},[]);
 if(!config.enabled||loading)return null;
 const digits=phone.replace(/\D/g,'');
 const waUrl=digits?'https://wa.me/'+digits+'?text='+encodeURIComponent(zh?'你好，我需要人工客服协助。':'Hello, I need help from customer support.'):'#';
 const title=zh?config.title_zh:config.title_en;
 const subtitle=zh?config.subtitle_zh:config.subtitle_en;
 const greeting=zh?config.greeting_zh:config.greeting_en;
 const fallback=zh?config.fallback_zh:config.fallback_en;
 return <div className="fixed bottom-6 right-6 z-[61] flex flex-col items-end gap-3" style={{fontFamily:'inherit'}}>
  {open&&<section className="w-[min(360px,calc(100vw-24px))] overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-2xl" role="dialog" aria-label={title}>
   <header className="px-4 py-4 text-white" style={{backgroundColor:config.launcher_bg}}>
    <div className="flex items-center justify-between gap-3"><div><h2 className="font-semibold">{title}</h2><p className="mt-1 text-xs text-white/80">{subtitle}</p></div><button type="button" onClick={()=>{setOpen(false);setSelected(null);}} aria-label="Close customer support" className="rounded-full p-2 text-white/90 hover:bg-white/15">✕</button></div>
   </header>
   <div className="max-h-[min(480px,65vh)] space-y-3 overflow-y-auto p-4 text-sm text-slate-800">
    <div className="max-w-[92%] whitespace-pre-wrap rounded-xl rounded-tl-sm bg-slate-100 p-3">{greeting}</div>
    {selected?<><div className="ml-auto max-w-[92%] rounded-xl rounded-tr-sm p-3 text-white" style={{backgroundColor:config.launcher_bg}}>{zh?selected.label_zh:selected.label_en}</div><div className="max-w-[95%] whitespace-pre-wrap rounded-xl rounded-tl-sm bg-slate-100 p-3 leading-relaxed">{zh?selected.answer_zh:selected.answer_en}</div><button type="button" onClick={()=>setSelected(null)} className="text-sm font-medium underline" style={{color:config.launcher_bg}}>{zh?'返回问题列表':'Back to questions'}</button></>:<div className="space-y-2">{config.faqs.filter(item=>(zh?item.label_zh:item.label_en).trim()).map(item=><button key={item.id} type="button" onClick={()=>setSelected(item)} className="flex w-full items-center justify-between gap-3 rounded-xl border border-slate-200 px-3 py-3 text-left transition hover:border-slate-400 hover:bg-slate-50"><span>{zh?item.label_zh:item.label_en}</span><span className="text-slate-400">›</span></button>)}</div>}
    <div className="rounded-xl border border-dashed border-slate-300 p-3">
     <p className="mb-2 text-xs leading-relaxed text-slate-600">{fallback}</p>
     <a href={waUrl} target="_blank" rel="noopener noreferrer" className="inline-flex w-full items-center justify-center gap-2 rounded-lg px-3 py-2.5 text-sm font-semibold text-white" style={{backgroundColor:'#25D366'}}> <span aria-hidden="true">◉</span>{zh?'联系 WhatsApp 人工客服':'Contact us on WhatsApp'}</a>
    </div>
   </div>
  </section>}
  <button type="button" onClick={()=>{setOpen(value=>!value);setSelected(null);}} aria-label={open?'Close customer support':'Open customer support'} className="group flex h-14 min-w-14 items-center justify-center gap-2 rounded-full px-4 shadow-lg transition hover:scale-[1.03] focus:outline-none focus:ring-4 focus:ring-slate-300" style={{backgroundColor:config.launcher_bg,color:config.launcher_color}}>
   <span className="text-2xl leading-none" aria-hidden="true">{config.launcher_icon||'💬'}</span><span className="text-sm font-medium">{zh?config.launcher_label_zh:config.launcher_label_en}</span>
  </button>
 </div>;
}
