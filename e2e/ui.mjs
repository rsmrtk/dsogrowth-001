// UI-тест OpenMRS O3 у справжньому Chromium: вхід, реєстрація синтетичного пацієнта, пошук.
// Пароль приходить з env (скрипт scripts/test-ui.sh бере його з Secret), у вивід не друкується.
import { chromium } from 'playwright';
import { writeFileSync } from 'node:fs';

const base = 'https://openmrs.rsmrtk-camp.online/openmrs/spa';
const out = process.env.OUT || '.';
const family = `Uitest${Date.now()}`;
// Chromium на macOS перевіряє TLS через Keychain, тож довіряє локальному кореневому CA
const browser = await chromium.launch(process.env.PW_EXECUTABLE ? { executablePath: process.env.PW_EXECUTABLE } : {});
const page = await browser.newPage({ ignoreHTTPSErrors: false });
const dump = async (name) => writeFileSync(`${out}/${name}.yaml`, await page.locator('body').ariaSnapshot());
try {
  await page.goto(`${base}/login`);
  await page.getByLabel(/username/i).fill('admin');
  await page.getByRole('button', { name: /continue/i }).click();
  await page.locator('input[type=password]').fill(process.env.OMRS_ADMIN_PASSWORD);
  await page.getByRole('button', { name: /log in/i }).click();
  // Вибір місця входу
  await page.waitForURL(/location|home/, { timeout: 60000 });
  if (page.url().includes('location')) {
    await page.getByRole('radio').first().check({ force: true });
    await page.getByRole('button', { name: /confirm/i }).click();
  }
  await page.waitForURL(/home/, { timeout: 60000 });
  console.log('вхід в UI: OK');
  await page.screenshot({ path: `${out}/01-home.png` });

  await page.goto(`${base}/patient-registration`);
  await page.getByLabel(/first name/i).fill('Synthetic');
  await page.getByLabel(/family name/i).fill(family);
  await page.getByText(/^female$/i).click();
  await page.getByRole('spinbutton', { name: /day, date of birth/i }).pressSequentially('01');
  await page.getByRole('spinbutton', { name: /month, date of birth/i }).pressSequentially('01');
  await page.getByRole('spinbutton', { name: /year, date of birth/i }).pressSequentially('1990');
  await page.screenshot({ path: `${out}/02-registration.png`, fullPage: true });
  await page.getByRole('button', { name: /register patient/i }).click();
  // Після реєстрації відкривається карта пацієнта
  await page.waitForURL(/\/patient\/[0-9a-f-]{36}\/chart/, { timeout: 60000 });
  console.log(`реєстрація в UI: OK, Synthetic ${family}`);
  await page.screenshot({ path: `${out}/03-chart.png` });

  await page.getByRole('button', { name: /search patient/i }).click();
  await page.getByRole('searchbox').first().fill(family);
  await page.keyboard.press('Enter');
  const hit = page.getByText(new RegExp(`Synthetic ${family}`)).first();
  await hit.waitFor({ timeout: 30000 });
  console.log(`пошук в UI за прізвищем ${family}: знайдено`);
  await page.screenshot({ path: `${out}/04-search.png` });
} catch (e) {
  await dump('error').catch(() => {});
  await page.screenshot({ path: `${out}/error.png`, fullPage: true }).catch(() => {});
  console.error('FAIL:', e.message.split('\n')[0]);
  process.exitCode = 1;
} finally {
  await browser.close();
}
