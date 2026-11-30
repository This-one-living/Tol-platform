import { useCallback, useEffect, useState, type ReactNode } from 'react'
import { ThemeContext, type ThemePreference } from './ThemeContext'

type ThemeState = {
  preference: ThemePreference
  storageError: boolean
}

const THEME_STORAGE_KEY = 'tol_theme_preference'

const isThemePreference = (value: string | null): value is ThemePreference =>
  value === 'light' || value === 'dark' || value === 'system'

const readThemePreference = (): ThemeState => {
  try {
    const storedPreference = localStorage.getItem(THEME_STORAGE_KEY)
    return {
      preference: isThemePreference(storedPreference) ? storedPreference : 'system',
      storageError: false,
    }
  } catch {
    return { preference: 'system', storageError: true }
  }
}

export function ThemeProvider({ children }: { children: ReactNode }) {
  const [theme, setTheme] = useState(readThemePreference)

  const setPreference = useCallback((preference: ThemePreference) => {
    let storageError = false
    try {
      localStorage.setItem(THEME_STORAGE_KEY, preference)
    } catch {
      storageError = true
    }
    setTheme({ preference, storageError })
  }, [])

  useEffect(() => {
    const colorScheme = window.matchMedia('(prefers-color-scheme: dark)')
    const applyPreference = () => {
      const useDarkTheme = theme.preference === 'dark'
        || (theme.preference === 'system' && colorScheme.matches)
      document.documentElement.dataset.theme = useDarkTheme ? 'dark' : 'light'
    }

    applyPreference()
    if (theme.preference !== 'system') return

    colorScheme.addEventListener('change', applyPreference)
    return () => colorScheme.removeEventListener('change', applyPreference)
  }, [theme.preference])

  return (
    <ThemeContext.Provider value={{
      preference: theme.preference,
      storageError: theme.storageError,
      setPreference,
    }}>
      {children}
    </ThemeContext.Provider>
  )
}
