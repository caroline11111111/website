import React,{useEffect,useState} from 'react';
import {supabase} from '../lib/supabase';
import {useLanguage} from '../context/LanguageContext';

type FaqItem={id:string;label_en:string;label_zh:string;answer_en:string;answer_zh:string};
type ChatConfig={enabled:boolean;launcher_icon:string;launcher_image?:string;launcher_bg:string;launcher_color:string;launcher_size?:number;launcher_label_en:string;launcher_label_zh:string;title_en:string;title_zh:string;subtitle_en:string;subtitle_zh:string;greeting_en:string;greeting_zh:string;fallback_en:string;fallback_zh:string;faqs:FaqItem[]};
const DEFAULT_FAQS:FaqItem[]=[
 {id:'authenticity',label_en:'Authenticity & Guarantee',label_zh:'商品真伪与保证',answer_en:'For details about authenticity checks or documentation for a specific item, please contact our team.',answer_zh:'如需了解特定商品的真伪检查方式或相关证明资料，请联系人工客服确认。'},
 {id:'condition',label_en:'Product Condition',label_zh:'商品成色',answer_en:'Please review the listing photos and description for the condition stated in the listing. Contact us if you need more details.',answer_zh:'请查看商品页面的照片和成色描述。如需进一步了解商品状况，请联系人工客服。'},
 {id:'payment',label_en:'Payment Methods',label_zh:'付款方式',answer_en:'Please contact our team on WhatsApp to confirm currently available payment methods and instructions.',answer_zh:'请通过 WhatsApp 联系客服，确认目前可用的付款方式及相关指示。'},
 {id:'shipping',label_en:'Shipping & Delivery',label_zh:'运输与配送',answer_en:'Shipping availability, fees and estimated delivery time depend on the destination and order details. Contact us for confirmation.',answer_zh:'运输服务是否可用、运费及预计配送时间取决于目的地和订单资料，请联系客服确认。'},
 {id:'returns',label_en:'Return & Refund',label_zh:'退货与退款',answer_en:'Please contact our team to confirm whether your request is eligible under the applicable return and refund policy before sending an item back.',answer_zh:'寄回商品之前，请先联系客服确认你的申请是否符合店铺退货与退款政策。'},
 {id:'international',label_en:'International Orders',label_zh:'国际订单',answer_en:'International delivery availability and any import duties depend on the destination. Contact us to confirm details for your country.',answer_zh:'国际配送服务及可能产生的进口税费取决于目的地，请联系客服确认你所在国家的具体安排。'}
];
const DEFAULT_CONFIG:ChatConfig={enabled:true,launcher_icon:'',launcher_image:'',launcher_bg:'#1f2937',launcher_color:'#ffffff',launcher_size:56,launcher_label_en:'Help',launcher_label_zh:'客服',title_en:'Customer Support',title_zh:'客服中心',subtitle_en:'Choose a topic to get an instant answer.',subtitle_zh:'请选择你想了解的问题。',greeting_en:'Hello! Welcome to our store. How can we help you today?',greeting_zh:'你好！欢迎来到我们的商店。请问有什么可以帮你？',fallback_en:'Could not find the answer you need? Our team can help you personally.',fallback_zh:'没有找到你需要的答案？欢迎联系人工客服。',faqs:DEFAULT_FAQS};
const normalize=(raw:any):ChatConfig=>({...DEFAULT_CONFIG,...raw,launcher_size:Math.min(88,Math.max(40,Number(raw?.launcher_size)||56)),faqs:Array.isArray(raw?.faqs)?raw.faqs:DEFAULT_FAQS});
export function CustomerSupportWidget(){
 const {language}=useLanguage();const zh=language==='zh';
 const[config,setConfig]=useState<ChatConfig>(DEFAULT_CONFIG);const[phone,setPhone]=useState('+601158892234');const[footerOffset,setFooterOffset]=useState(24);const[open,setOpen]=useState(false);const[selected,setSelected]=useState<FaqItem|null>(null);const[loading,setLoading]=useState(true);
 useEffect(()=>{const updatePosition=()=>{const footer=document.querySelector('footer');if(!footer){setFooterOffset(24);return;}const top=footer.getBoundingClientRect().top;setFooterOffset(Math.max(24,Math.ceil(window.innerHeight-top+16)));};updatePosition();window.addEventListener('scroll',updatePosition,{passive:true});window.addEventListener('resize',updatePosition);const footer=document.querySelector('footer');const observer=footer&&typeof ResizeObserver!=='undefined'?new ResizeObserver(updatePosition):null;if(footer&&observer)observer.observe(footer);return()=>{window.removeEventListener('scroll',updatePosition);window.removeEventListener('resize',updatePosition);observer?.disconnect();};},[]);
 useEffect(()=>{let alive=true;const loadSettings=async()=>{const[chat,wa]=await Promise.all([
  supabase.from('site_settings').select('setting_value').eq('setting_key','storefront_chatbot_settings').maybeSingle(),
  supabase.from('site_settings').select('setting_value').eq('setting_key','whatsapp_support_phone').maybeSingle()
 ]);if(!alive)return;if(chat.data?.setting_value)setConfig(normalize(chat.data.setting_value));const value=(wa.data?.setting_value as {phone?:string}|null)?.phone;if(value)setPhone(value);setLoading(false);};void loadSettings();
  // Realtime is used when available; polling is the fallback because site_settings
  // may not be included in the project's Realtime publication.
  const channel=supabase.channel('storefront-chatbot-settings').on('postgres_changes',{event:'*',schema:'public',table:'site_settings',filter:'setting_key=eq.storefront_chatbot_settings'},()=>{void loadSettings();}).subscribe();
  const refresh=()=>{if(document.visibilityState==='visible')void loadSettings();};
  window.addEventListener('focus',refresh);document.addEventListener('visibilitychange',refresh);
  const interval=window.setInterval(()=>{if(document.visibilityState==='visible')void loadSettings();},5000);
  return()=>{alive=false;window.clearInterval(interval);window.removeEventListener('focus',refresh);document.removeEventListener('visibilitychange',refresh);void supabase.removeChannel(channel);};
 },[]);
 if(!config.enabled)return null;
 const digits=phone.replace(/\D/g,'');
 const waUrl=digits?'https://wa.me/'+digits+'?text='+encodeURIComponent(zh?'你好，我需要人工客服协助。':'Hello, I need help from customer support.'):'#';
 const title=zh?config.title_zh:config.title_en;
 const subtitle=zh?config.subtitle_zh:config.subtitle_en;
 const greeting=zh?config.greeting_zh:config.greeting_en;
 const fallback=zh?config.fallback_zh:config.fallback_en;
 const launcherImage=/^data:image\/(png|jpeg|webp|gif);base64,/i.test(config.launcher_image||'')?config.launcher_image:'';
 const launcherSize=Math.min(88,Math.max(40,Number(config.launcher_size)||56));
 return <div className="fixed right-6 z-[61] flex flex-col items-end gap-3" style={{fontFamily:'inherit',bottom:footerOffset}}>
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
  <button type="button" onClick={()=>{setOpen(value=>!value);setSelected(null);}} aria-label={open?'Close customer support':'Open customer support'} className="group inline-flex items-center justify-center gap-2 rounded-full shadow-lg transition hover:scale-[1.03] focus:outline-none focus:ring-4 focus:ring-slate-300" style={{backgroundColor:config.launcher_bg,color:config.launcher_color,height:launcherSize,minWidth:launcherSize,paddingLeft:launcherSize*0.28,paddingRight:launcherSize*0.28}}>
   {launcherImage?<img src={launcherImage} alt="" className="object-contain" aria-hidden="true" style={{width:launcherSize*0.46,height:launcherSize*0.46}}/>:<svg className="shrink-0" viewBox="0 0 24 24" style={{width:launcherSize*0.46,height:launcherSize*0.46}} fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M21 11.5a8.5 8.5 0 0 1-8.5 8.5 8.4 8.4 0 0 1-4-.99L3 21l1.99-5.5A8.4 8.4 0 0 1 4 11.5 8.5 8.5 0 0 1 12.5 3H13a8.5 8.5 0 0 1 8 8.5Z"/></svg>}<span className="font-medium leading-none" style={{fontSize:Math.max(11,launcherSize*0.25)}}>{zh?config.launcher_label_zh:config.launcher_label_en}</span>
  </button>
 </div>;
}
