# Inter

The font of the interface. No other free font is closer to the one on macOS, so both apps look alike.

- **Source:** the files of the Fedora package `rsms-inter-fonts` 4.1, which are those of the [Inter project](https://github.com/rsms/inter)
- **License:** [SIL Open Font License 1.1](OFL-1.1.txt). Every release has a copy in `licenses/`.
- **Changes:** only Latin, Greek and Cyrillic letters and the symbols that the app needs, without hinting. For everything else, the app uses the fonts of the system.

To make the files again, run this next to the original ones. `hb-subset` belongs to HarfBuzz.

```sh
for weight in Regular Medium SemiBold Bold; do
    hb-subset "Inter-$weight.ttf" -o "small/Inter-$weight.ttf" \
        --unicodes='20-7E,A0-17F,192,1A0-1A1,1AF-1B0,1CD-1DC,1E6-1E7,218-21B,237,259,2C6-2C7,2D8-2DD,300-304,306-30C,31B,323,326-328,37E,384-38A,38C,38E-3A1,3A3-3CE,400-45F,490-491,1E80-1E85,1E9E,1EA0-1EF9,2002-2003,2009-200A,2010-2015,2018-201E,2020-2022,2026,202F,2030,2032-2033,2039-203A,2044,2070,2074-2079,2080-2089,20A0-20BF,2113,2116,2122,2126,212E,2190-2199,21B5,21B9,21D0-21D4,21E7,2202,2206,220F,2211-2212,2215,2219-221A,221E,222B,2248,2260,2264-2265,2303,2318,2325,232B,23CE,25A0-25A1,25B2-25B3,25B6-25B7,25BA,25BC-25BD,25C0-25C1,25C6-25C7,25CA-25CB,25CF,2713,2715' \
        --layout-features='kern,mark,mkmk,ccmp,locl,tnum' --no-hinting \
        --name-IDs='0,1,2,3,4,5,6,13,14,16,17'
done
```
