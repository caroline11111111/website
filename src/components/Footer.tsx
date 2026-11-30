import React from 'react';
import { useLanguage } from '../context/LanguageContext';
import {useTheme,themeToCssVars} from '../context/ThemeContext';

export const Footer: React.FC<{onNavigatePolicy?:()=>void}> = ({onNavigatePolicy}) => {
  const { language: lang } = useLanguage();
  const { currentTheme } = useTheme();

  return (
    <footer className="w-full py-8 px-6 mt-auto border-t text-sm" style={{...themeToCssVars(currentTheme),backgroundColor:"var(--theme-surface)",color:"var(--theme-text-primary)",borderColor:"var(--theme-border)"}}>
      <div className="max-w-7xl mx-auto flex flex-col md:flex-row items-center justify-between gap-4">
        <button onClick={onNavigatePolicy} className="underline underline-offset-4 text-xs">{lang==='zh'?'网站政策':'Store Policies'}</button>
      </div>
    </footer>
  );
};
