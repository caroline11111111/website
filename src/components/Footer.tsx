import React from 'react';
import { useLanguage } from '../context/LanguageContext';
import {useTheme,themeToCssVars} from '../context/ThemeContext';

export const Footer: React.FC<{onNavigatePolicy?:()=>void}> = ({onNavigatePolicy}) => {
  const { language: lang, setLanguage: setLang } = useLanguage();
  const { currentTheme } = useTheme();

  return (
    <footer className="w-full py-8 px-6 mt-auto border-t text-sm" style={{...themeToCssVars(currentTheme),backgroundColor:"var(--theme-surface)",color:"var(--theme-text-primary)",borderColor:"var(--theme-border)"}}>
      <div className="max-w-7xl mx-auto flex flex-col md:flex-row items-center justify-between gap-4">
        {/* 语言切换器 */}
        <div className="flex items-center space-x-4">
          <span className="font-medium">{lang==='zh'?'语言：':'Language:'}</span>
          <button
            onClick={() => setLang('en')}
            className={`px-3 py-1 rounded transition-all ${lang === 'en' ? 'bg-black text-white font-bold' : 'bg-white border border-gray-300 hover:bg-gray-50'}`}
          >
            English
          </button>
          <button
            onClick={() => setLang('zh')}
            className={`px-3 py-1 rounded transition-all ${lang === 'zh' ? 'bg-black text-white font-bold' : 'bg-white border border-gray-300 hover:bg-gray-50'}`}
          >
            简体中文
          </button>
        </div>
        <button onClick={onNavigatePolicy} className="underline underline-offset-4 text-xs">{lang==='zh'?'网站政策':'Store Policies'}</button>
      </div>
    </footer>
  );
};
