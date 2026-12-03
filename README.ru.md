# FreeBSD для NAPI2 (Rockchip RK3568)

FreeBSD 15.1-RELEASE (arm64) на плате NAPI2. В репозитории: патчи ядра,
device tree, скрипты сборки ядра и загрузочного образа. Готовый образ лежит в
[Releases](../../releases). Подробности на английском: [README.md](README.md).

## Что работает

- Загрузка через U-Boot 2026.04 (EFI) с SD и с eMMC.
- eMMC в режиме HS200 (200 МГц, 8 бит), с патчами. Проверено: чтение всей
  eMMC, запись и сверка 4 ГБ, установка системы на eMMC и загрузка с неё.
- SD-карта.
- end0 (`eqos1`): 1 Гбит/с. MAC берётся из OTP процессора: его считает U-Boot,
  а патч 0004 научил драйвер читать его из DT.

Не работает или не проверено:
- end1 не проверен;
- USB работает частично;
- RTC не работает, время берётся по NTP;
- RS485, I2C, GPIO не проверены.

## Быстрый старт

```sh
xz -dc napi2-freebsd-15.1.img.xz | sudo dd of=/dev/sdX bs=1M conv=fsync status=progress
```

Вставить карту в плату и включить: U-Boot сначала ищет систему на SD.

- Консоль: serial2, 1500000.
- Сеть: DHCP.
- Логины: `root`/`root` и `freebsd`/`freebsd`. **Пароли смените.**

Установка на eMMC: загрузиться с SD и выполнить `napi2-install-emmc`. Скрипт
сохраняет U-Boot в первых 16 МБ, **всё остальное на eMMC стирается**. Затем
вынуть SD-карту и перезагрузиться.

## Сборка

- Ядро: `scripts/build-kernel.sh`. Работает на FreeBSD и на Linux через
  `tools/build/make.py` и LLVM. Сборка воспроизводимая: sha256 ядра совпадает с релизным.
- Образ: `scripts/make-image.sh` (FreeBSD, root).

## Патчи

1. `0001`: upstream-коммит FreeBSD 9c85482ca5, флаг `RK_CLK_MUX_ROUND_PARENT`.
2. `0002`: этот флаг для `cclk_emmc_sel`, как в main 6925f2caed.
3. `0003`: драйвер eMMC RK3568.
   - Тактирование, как в main 40363144e8.
   - Настройка DLL, как в Linux. В стоковом коде перепутаны биты start и reset.
   - Методы tuning, UHS и VCCQ для HS200.
4. `0004`: `eqos` берёт MAC из DT.

Патчи 0003 (в части DLL и UHS) и 0004 в официальной FreeBSD пока отсутствуют.
