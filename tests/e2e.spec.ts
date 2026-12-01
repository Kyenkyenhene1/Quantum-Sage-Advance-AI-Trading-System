import { test, expect } from '@playwright/test'

test('login page loads with the QuantumSage title', async ({ page }) => {
  await page.goto('http://localhost:3000/login')
  await expect(page).toHaveTitle(/QuantumSage/i)
  await expect(page.getByRole('heading', { name: 'Login' })).toBeVisible()
})
