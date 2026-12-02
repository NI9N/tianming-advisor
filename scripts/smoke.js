#!/usr/bin/env node
'use strict';
/**
 * scripts/smoke.js —— 排盘口径回归
 *
 * 用 README「示例输出」那组虚构数据（1990-07-20 09:30 北京 男）实跑 chart.js + astro.js，
 * 断言关键值。目的只有一个：README 里那些数字一旦漂移，CI 立刻红。
 *
 * 跑法：node scripts/smoke.js（需要先 npm ci）
 */

const { spawnSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'tianming-smoke-'));
const CFG = path.join(TMP, 'config.yaml');

// 与 README 示例一致的虚构用户，不含任何真实个人数据
fs.writeFileSync(
  CFG,
  [
    'birth:',
    '  year: 1990',
    '  month: 7',
    '  day: 20',
    '  hour: 9',
    '  minute: 30',
    '  gender: male',
    '  timezone_offset: 8',
    'location:',
    '  name: 北京',
    '  latitude: 39.90',
    '  longitude: 116.41',
    'personality:',
    '  mbti: ""',
    '  holland: ""',
    '  drivers: []',
    '  traits: []',
    ''
  ].join('\n'),
  'utf8'
);

let failed = 0;

function fail(msg) {
  failed += 1;
  console.error('✗ ' + msg);
}

function run(script, args) {
  const out = spawnSync(process.execPath, [path.join(ROOT, 'scripts', script), ...args], {
    env: { ...process.env, TIANMING_CONFIG: CFG },
    encoding: 'utf8',
    maxBuffer: 32 * 1024 * 1024
  });
  if (out.status !== 0) {
    console.error(out.stdout || '');
    console.error(out.stderr || '');
    throw new Error(`${script} 退出码 ${out.status}`);
  }
  return JSON.parse(out.stdout);
}

function eq(label, actual, expected) {
  if (actual === expected) return console.log(`✓ ${label} = ${actual}`);
  fail(`${label}：期望 ${JSON.stringify(expected)}，实际 ${JSON.stringify(actual)}`);
}

function close(label, actual, expected, tol) {
  const ok = typeof actual === 'number' && Math.abs(actual - expected) <= tol;
  if (ok) return console.log(`✓ ${label} ≈ ${actual}`);
  fail(`${label}：期望 ${expected}±${tol}，实际 ${actual}`);
}

try {
  const chart = run('chart.js', [
    '--year=1990', '--month=7', '--day=20',
    '--hour=9', '--minute=30', '--gender=male'
  ]);
  const astro = run('astro.js', [
    '--year=1990', '--month=7', '--day=20',
    '--hour=9', '--minute=30', '--gender=male'
  ]);

  // 真太阳时：夏令时 −60 / 经度 −14.36 / 均时差 −6.28，合计 −81，08:09 辰时
  eq('真太阳时总偏移', chart.trueSolarTime.offsetMinutes, -81);
  eq('校正后分钟', chart.trueSolarTime.adjustedBirth.minute, 9);
  eq('校正后小时', chart.trueSolarTime.adjustedBirth.hour, 8);
  eq('四柱', [chart.bazi.siZhu.year, chart.bazi.siZhu.month, chart.bazi.siZhu.day, chart.bazi.siZhu.hour]
    .map((p) => p.gan + p.zhi).join(' / '), '庚午 / 癸未 / 丙戌 / 壬辰');
  eq('时柱十神', chart.bazi.shiShen.hour, '七杀');
  eq('格局', chart.bazi.enrichment.格局.primary, '伤官格');
  eq('旺衰', chart.bazi.enrichment.旺衰.score, -2.3);
  eq('调候用神', chart.bazi.enrichment.调候用神.join('、'), '壬、庚');
  eq('最旺五行', chart.bazi.enrichment.五行统计.strongest.join('、'), '土');
  eq('土统计', chart.bazi.enrichment.五行统计.withCangGan.土, 3.5);
  eq('缺五行', chart.bazi.enrichment.五行统计.missing.join('、'), '木');

  const dy = (chart.bazi.dayun || []).find((d) => 2026 >= d.startYear && 2026 <= d.endYear);
  eq('2026 所在大运', dy ? dy.ganZhi.gan + dy.ganZhi.zhi : null, '丁亥');
  eq('大运起止年', dy ? `${dy.startYear}-${dy.endYear}` : null, '2026-2035');

  const rel = (chart.bazi.enrichment.地支关系 || []).map((r) => r.type + r.zhi.join('')).sort();
  eq('地支关系', rel.join(' / '), ['六冲戌辰', '六合午未', '相刑未戌', '拱会午未', '拱合午戌'].sort().join(' / '));

  // 星盘：上升按 157°，太阳 117°，月亮 89°
  close('上升黄经', astro.rising && astro.rising.longitude, 157.2, 0.2);
  close('太阳黄经', astro.sun && astro.sun.longitude, 117.06, 0.2);
  close('月亮黄经', astro.moon && astro.moon.longitude, 88.64, 0.5);
} catch (e) {
  fail(e.message);
} finally {
  fs.rmSync(TMP, { recursive: true, force: true });
}

if (failed > 0) {
  console.error(`\n排盘口径回归失败：${failed} 项`);
  process.exit(1);
}
console.log('\n排盘口径回归通过');
