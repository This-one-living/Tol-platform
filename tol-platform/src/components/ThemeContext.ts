import { createContext, useContext } from 'react'

export type ThemePreference = 'light' | 'dark' | 'system'

export type ThemeContextValue = {
  preference: ThemePreference
  storageError: boolean
  setPreference: (preference: ThemePreference) => void
}

export const ThemeContext = createContext<ThemeContextValue | null>(null)

export function useThemePreference() {
  const context = useContext(ThemeContext)
  if (!context) throw new Error('useThemePreference must be used within ThemeProvider.')
  return context
}
