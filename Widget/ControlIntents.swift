import AppIntents
import AudioToolbox
import Foundation
import UIKit
import WidgetKit

/// 小组件控车执行器：复用 App 的 ArcApi.operate，
/// token/VIN/seq/deviceId 走 App Group 共享区（SharedStore/Prefs）。
/// 读不到（未登录、没打开过新版 App 同步、或免费签名剥离 App Group）
/// 时明确报错并把原因写进快照显示，不静默失败。
enum WidgetControl {
    /// 点按触控反馈（v1.5.4 Yard 要求，v1.5.6 开关双音）：中等强度震动 + 一声短
    /// 提示音，在 perform 一开始触发、不等下发，手感跟手指同步。
    /// 提示音走系统声音服务（AudioServicesPlaySystemSound）：跟随
    /// 手机响铃/静音模式，响铃出声、静音不出声，音量跟铃声走，
    /// 不用读静音开关（iOS 也没有公开 API 读）。样本是 Yard 试听选定的
    /// 开/解锁类用 4 号柔和马林巴、关/锁类用 6 号毛毡钢琴（v1.5.6
    /// Yard 定，听音辨方向），两样本小音量内嵌 base64，首次点按
    /// 写临时文件注册成系统声音。寻车算开启动作，用马林巴。
    /// 限制如实说：小组件按钮在扩展进程执行，系统可能抑制震动
    /// 和声音，出不出以实机为准；被抑制无副作用，动画反馈仍在。
    private static var openSoundID: SystemSoundID = 0
    private static var closeSoundID: SystemSoundID = 0
    /// opening=true 开/解锁类动作（马林巴），false 关/锁类（毛毡钢琴）
    private static func tapFeedback(opening: Bool) {
        let generator = UIImpactFeedbackGenerator(style: .heavy)
        generator.prepare()
        generator.impactOccurred(intensity: 1.0)
        // 扩展进程里 UIFeedbackGenerator 常被系统抑制（v1.5.45 实测无震动），
        // 叠加系统触感音 1519（peek 震动）提高命中率；仍可能被系统吞，
        // 动画与提示音是兜底反馈。
        AudioServicesPlaySystemSound(1519)
        if opening {
            if openSoundID == 0 {
            let b64 = ""
            + "UklGRmRuAABXQVZFZm10IBAAAAABAAEARKwAAIhYAQACABAAZGF0YUBuAAAAAAoAKABYAJcA4gA0"
            + "AYgB3AEqAm8CqQLXAvcCCwMTAxEDBwP4AuQCzwK4AqAChwJsAk4CKgL/AcwBjwFHAfQAlwAwAMT/"
            + "Uf/b/mP+7P12/QH9jPwX/J77HvuV+gD6W/mo+OX3Ffc+9mT1kvTR8y7ztPJw8m3ytvJS80X0kPUw"
            + "9x/5Ufu4/UMA3wJ4BfsHUwpxDEYOyA/xEL4RMhJTEigSvxEjEWEQiA+jDrwN2wwDDDcLdwq/CQsJ"
            + "VQiYB80G8AX/BPkD3QKvAXQAMP/p/aT8Zvsz+gz58Pfc9sz1u/Sg83byN/Hf723u5OxK66rpE+iX"
            + "5kvlR+Sh43HjyuO85FHmjOhs6+Tu5PJU9xv8/gDaBYkK6w7gElEWLBllG/oc7R1IHhseeB13HC0b"
            + "tBkeGH8W5hRdE+kRjRBGDxEO5gy9C44KVAkICKcGMQWoAxACbwDM/i39mfsV+qX4SfcA9sf0mPNs"
            + "8jzxAPC17lXt4utf6tXoTufc5ZHkguPG4nHil+JI45Hkd+b46A7sq++48x74u/xwARoGlwrHDo4S"
            + "1RWNGKoaKhwRHWcdPB2iHK4bdRoOGY0XARZ5FP8SmBFGEAYP1Q2sDIQLVQoaCc4Hbwb7BHUD4gFG"
            + "AKn+EP2B+wH6lfg79/T1u/SM82HyMvH577PuXO3164LqDOmd50bmGOUn5IjjT+OO41PkqeWU5xPq"
            + "Hu2n8Jn03PhR/dgBUwagCqEOPBJdFfMX9hljGz4ckBxnHNUb7RrEGW8YABeGFQ8UoxJIEf8Pxg6Y"
            + "DXEMSgscCuEIlQc3BsUEQwO0AR0Ahv7y/Gn77vmF+C736fWx9IPzWPIr8fbvte5n7Q3squpH6fDn"
            + "suag5czkSeQp5H/kVeW25qboIush7pfxbvWP+d39OQKGBqUKeg7rEecUXRdHGaIachvAG5obDxsz"
            + "GhkZ1Rd3Fg4VphNIEvgQtw+EDlsNNgwQC+IJpwhcB/8FkAQSA4cB9v9k/tb8Ufvb+Xb4Ivfe9aj0"
            + "e/NS8ifx9u+87nftKezW6ofpRegh5ynmb+UH5f/kaeVQ5rvnrukl7BnvevI39jf6X/6SArQGpwpR"
            + "DpsRdBTNFp8Y6RmvGvka1RpRGoEZdRhAF/IVmRRAE+4RqBBwD0IOHQ36C9UKqAluCCQHyAVcBOEC"
            + "WwHP/0L+ufw6+8n5aPgX99X1ofR1807yJvH678fui+1J7Abryeme6JHnsuYS5sLl0eVN5kLntuir"
            + "6h3tBfBT8/X21frZ/uQC3AalCicOTBEDFEAW/Bc3GfMZOhoYGpsZ1RjWF7AWcRUnFNsSlRFZECgP"
            + "AA7eDL4LmgptCTQI6waSBSgEsQIvAan/If6e/CT7t/la+Az3zfWb9HHzTfIp8QHw1e6j7W7sOusP"
            + "6vnoAug757Pmeuae5iznLeio6Z7rC+7m8CD0qfdq+0v/LwMAB6EK/Q3+EJYTuBVfF4sYPhmCGWIZ"
            + "6xgvGD0XJBbzFLcTeBI9EQsQ4Q6+DaAMgQtfCjMJ+wezBlwF9QOBAgQBg/8B/oP8Dvum+U34AvfG"
            + "9Zf0cPNO8i7xDPDn7r/tluxx61jqVel16MTnU+cv52bnBOgR6ZLqiOzu7rzx5PRU+Pb7tf91Ax8H"
            + "mgrRDbEQKxM0FcgW5ReQGNEYsxhCGI8XqBadFXkUShMXEucQvA+ZDnsNYAxECyMK+QjBB3wGJgXD"
            + "A1MC2gBe/+H9afz5+pb5QPj69sH1lPRw81HyNfEZ8Pzu3u3B7KvrpOq06ejoTejx5+HnKujW6O3p"
            + "c+to7cjvifKd9fT4evwXALQDOgeRCqUNZRDCErQUNRZFF+kXJxgKGJ8X9RYZFhoVAxTfErgRkRBv"
            + "D1IOOQ0hDAcL6Am+CIgHRAbyBJEDJQKxADr/wv1P/OX6hvk1+PL2vPWS9HLzV/JA8SrwFO8A7vDs"
            + "6Ovy6hTqXOnW6I3okOjp6KLpwupM7EDumPBL8032jfn2/HMA7gNRB4YKeQ0aEF0SOBSnFasWRxeD"
            + "F2gXAhdgFo4VmhSPE3cSWhE8ECIPCw72DOILygqsCYQIUAcOBr0EYAP4AYkAFv+k/Tb80fp3+Sr4"
            + "6/a59ZP0dfNf8k3xPfAw7yXuIe0o7EHrdurR6V3pKOk86aTpaeqR6x7tD+9f8QX09PYc+mr9yAAj"
            + "BGUHeApMDdAP+hHAEx8VFxasFuUWyxZrFtAVCBUfFB8TERL+EOkP1Q7EDbQMoguNCnEJSggYB9gF"
            + "igQwA8wBYQD0/of9Hvy++mn5Ifjm9rf1lPR782nyXPFT8E3vTe5V7Wrsk+vY6kXq5OnA6eTpWuoq"
            + "61js5+3W7x7yt/ST96T61/0YAVQEdQdpCh8NiA+ZEUsTmhSHFRUWTBY0FtkVRRWGFKcTsRKtEaMQ"
            + "lg+JDn0NcQxjC1AKNgkRCOAGogVXBAEDoQE6ANL+av0H/Kz6XPkY+OH2t/WY9ILzdfJt8Wvwbu94"
            + "7ovtrezl6zzruepp6lbqieoM6+XrGe2q7pXw1PJf9Sr4Jfs+/mIBgASDB1kK8gxADzsR2RIaFPwU"
            + "hRW5FaMVTBW/FAgUMhNGEkwRShBFDz4ONw0vDCQLEwr7CNgHqQZtBSUE0gJ2ARQAsf5P/fH7m/pQ"
            + "+RD43fa39Zz0i/OD8oHxhfCR76Tuw+3z7Drsn+st6+3q6eoq67nrm+zU7WXvTPGD8wD2ufie+57+"
            + "pwGoBI0HRgrEDPoO3xBsEp4TdxT5FCsVFhXDFD0UjhPBEt0R7BDyD/QO9A3yDO0L5QrXCcAInwdy"
            + "BjkF9AOlAk0B8f+R/jT92/uK+kT5Cfjb9rn1ovSW85Lyl/Gi8Lbv0+7+7Trtj+wE7KHrcOt768nr"
            + "YuxL7YjuGfD78Sn0mvZB+RH8+f7nAcwElQczCpcMtQ6FEAESJhP1E3IUohSPFEAUvxMYE1ISdxGO"
            + "EJwPpQ6qDawMrAumCpoJhghnBzwGBgXEA3gCJAHM/3L+Gv3G+3v6OfkD+Nr2vPWq9KLzpPKu8cHw"
            + "3e8E7znugu3l7GjsFOzy6wnsY+wG7fbtNu/H8KTyyfQs98L5ffxN/yIC7QSbBx8KagxyDi4QmRGy"
            + "EngT8BMeFAsUwBNFE6US5xEUETIQRw9WDmENaAxrC2gKXwlMCC8HBwbTBJQDTAL8AKn/VP4B/bP7"
            + "bPow+f732fbA9bP0sPO38sjx4fAG8Dbvd+7M7TvtzOyG7HHsluz77KbtnO7f727xRvNh9bf3PPrj"
            + "/J3/WQIKBZ8HCQo9DC8O2Q81EUES/xJyE58TjRNFE88SNRJ+EbMQ2A/0DgkOGA0kDCoLKgojCRMI"
            + "+AbSBaEEZQMhAtUAh/83/un8oPte+if5+vfa9sb1vfS/88zy4/EE8TDwa++27hbuku0w7fjs7+wg"
            + "7Y/tQu4974HwD/Lh8/P1PPiw+kP95/+MAiQFoAfzCRAM7g2GD9MQ1BGKEvgSIxMSE80SXBLIERgR"
            + "VBCAD6IOvA3RDOAL6grtCegI2gfBBp4FcAQ3A/cBsABm/xr+0fyO+1H6H/n499z2zPXI9NDz4vL/"
            + "8SjxXfCg7/buYu7q7ZTtaO1s7aftH+7Z7tnvHvGq8nb0f/a6+B77n/0sALsCPAWgB9wJ4wuuDTUP"
            + "dBBrERkSghKsEpsSWRLtEV8RtRD3DyoPUQ5xDYoMnQuqCrAJrQiiB4sGagU/BAoDzQGKAEX///27"
            + "/Hz7RfoY+fX33/bU9dX04vP68h7yTfGK8NfvN++u7kHu+O3X7ebtK+6s7m3vcPC28T/zBfUE9zP5"
            + "h/v1/W4A5gJQBZ4HxAm3C28N5g4YEAQRqxEQEjgSKRLpEYER+BBUEJwP1Q4CDicNRAxbC2sKcwlz"
            + "CGoHVgY4BRAE3gKlAWYAJv/l/ab8bPs6+hL59Pfj9t314/T18xPzPfJ08bnwD/B57/rume5b7kXu"
            + "X+6t7jbv/O8C8UnyzvOP9YT3pvnq+0b+qwAOA2IFmgerCYsLMQ2ZDr8PoRBBEaIRyBG5EXwRGBGU"
            + "EPYPQw+CDrQN3Qz/CxkLLAo4CToIMwciBgYF4QOzAn0BQwAI/8v9kfxd+zD6Dfn09+j25/Xy9Ar0"
            + "LvNe8pzx6vBI8LvvR+/x7r3usu7V7i3vvO+H8JDx1vJY9BL2/vcT+kj8kv7kADMDcgWVB5IJXwv1"
            + "DE4OaA9BENoQNxFcEU0RExGyEDMQmQ/sDjAOZw2VDLsL2ArvCfwIAQj8Bu4F1QSzA4gCVwEhAOr+"
            + "sv1+/E77J/oJ+fX37fby9QL1IPRK84HyxvEb8YLw/++U70jvHu8d70rvqe8/8A7xGfJf8930kPZy"
            + "+Hv6ofza/hkBVQOABY8HeQk0C7oMBQ4TD+MPdxDQEPMQ5RCsEE8Q1A8/D5cO4A0cDU4MdwuYCrEJ"
            + "wgjJB8cGuwWlBIYDXwIxAQAAzf6b/Wv8Qfse+gX59/f09v71FPU39GbzpPLw8U3xvfBC8OLvn+9/"
            + "74fvvO8j8L/wkvGe8uLzXfUJ9+L43vr2/B7/SwF0A4sFiAdfCQkLfwy+DcEOiQ8WEGsQjRB/EEkQ"
            + "7w93D+cORA6RDdIMCAw1C1kKdQmICJIHkgaIBXUEWQM2Ag0B4P+y/oT9Wfw0+xf6A/n69/z2C/Ym"
            + "9U/0hPPI8hzygPH48IbwL/D179/v8O8t8JrwO/ES8h/zYvTY9X33TPk9+0b9Xv96AZADlQV/B0UJ"
            + "3wpGDHgNcQ4xD7gPChAqEB0Q6A+RDx0Pkg7zDUQNiQzCC/MKGgo5CU8IWwdeBlcFRwQuAw4C6QDB"
            + "/5f+bv1I/Cj7EPoB+f33BfcZ9jn1aPSj8+7ySPK08TTxy/B88EvwPvBX8JvwD/G08Y7ym/Pc9E72"
            + "7fey+Zf7kv2b/6YBqgOdBXUHKgm1Cg4MNA0jDtsOXQ+rD8oPvQ+KDzYPxQ4+DqMN+AxBDH4Lsgrc"
            + "Cf4IFgglByoGJgUZBAQD6AHGAKP/ff5Z/Tj8HfsK+gH5AvgO9yj2TvWB9MPzFPN18unxcPEP8cnw"
            + "ofCb8LzwCPGB8SryBvMU9FP1wPZX+BP67Pva/dT/zgHCA6QFawcQCYsK2AvyDNcNiA4FD1APbQ9g"
            + "Dy8P3Q5wDuwNVQ2uDPoLOwtyCp8JxAjeB/AG+AX2BOwD2gLCAaQAhf9k/kX9KfwT+wX6AfkH+Bn3"
            + "N/Zj9Zz05PM786PyHvKt8VTxFvH28PjwIPFy8fDxnfJ784j0xfUt9774cPo+/B7+CAD0AdcDqAVg"
            + "B/UIYgqiC7EMjg03Dq8O9w4TDwYP1g6GDhwOmw0IDWUMtQv5CjMKYwmKCKcHuwbGBccEwAOyAp0B"
            + "gwBp/0z+Mv0b/Ar7AfoC+Q34JPdI9nn1uPQG9GPz0vJT8urxmPFi8UrxU/GC8drxXfIN8+zz+fQz"
            + "9pf3IPnJ+ov8X/47ABcC6gOsBVMH2gg6Cm0LcgxGDekNWw6gDrsOrg5/DjIOyg1NDb0MHQxxC7gK"
            + "9QkoCVEIcQeHBpUFmQSVA4oCeQFjAE3/Nf4f/Q78Avv++QT5FPgx91n2kPXU9Cj0jPMB84nyJ/Ld"
            + "8a7xnfGt8ePxQPLH8nrzWvRm9Z32/Pd++R771fyc/moAOAL8A64FRwe/CBEKOQs0DAANnA0KDkwO"
            + "ZQ5ZDisO3w17DQANcwzXCy0LeAq4Ce0IGQg8B1UGZAVsBGsDYwJWAUQAMv8f/g79Afz6+vz5Bvkc"
            + "+D33bPan9fL0S/S18zDzwPJk8iHy+fHv8QbyQfKj8i7z5PPF9ND1BPdd+Nj5b/sb/db+lgBWAgsE"
            + "rwU5B6QI6gkHC/gLvAxSDbsN+w0SDgYO2Q2PDS0NtQwrDJIL7Ao5CnsJtAjiBwcHIwY1BT8EQQM9"
            + "AjMBJgAY/wr+/fz1+/T6+vkK+SX4S/d/9sD1EPVv9N/zYPP28qLyZfJE8kDyXvKe8gXzk/NL9Cz1"
            + "NvZm97v4Lvq8+179Df/AAHICGQSuBSsHiQjDCdUKvQt5DAkNbw2rDcENtQ2JDUEN4QxsDOULTgur"
            + "CvsJQAl7CKwH0wbxBQYFEwQZAxgCEgEJAP/+9f3u/Ov77vr5+Q75Lvha95L22fUu9ZP0CfSR8y3z"
            + "3/Kp8o7ykfK08vryZPP286/0kPWY9sX3FPmB+gb8nv1B/+gAjAIlBK0FHQduCJwJpAqDCzgMwwwk"
            + "DV4Ncw1mDTsN9AyWDCQMoAsMC2sKvgkGCUMIdgegBsEF2QTpA/EC9AHyAO7/5/7i/d/84fvp+vn5"
            + "E/k4+Gn3p/by9U31uPQz9MHzY/Mc8+zy2PLg8gnzU/PC81b0EfXy9fj2Ifhr+dH6Tfza/XL/DAGk"
            + "AjAEqwUOB1MIdgl1CksL+Qt+DNsMEw0mDRkN7gypDE0M3QtcC8sKLAqCCcwIDAhCB24GkQWsBL8D"
            + "ywLRAdIA0v/Q/s/90fzX++X6+vkZ+UP4efe89g32bfXd9F708vOa81nzL/Mg8y/zXPOr8x30tPRv"
            + "9VD2VPd6+L75HfuR/BT+of8vAboCOgSoBf4GOAhRCUYKFAu7CzsMlQzJDNwMzgykDGEMBgyYCxkL"
            + "iwrvCUcJkwjWBw4HPQZjBYAElgOlAq4BtAC4/7r+vf3E/M/74fr7+R/5TviJ99H2J/aN9QL1ifQj"
            + "9NHzlfNy82jzfPOu8wH0dvQP9cv1q/at98/4Dvpl+9H8S/7N/08BzgJCBKQF7gYdCCwJGAreCn8L"
            + "+gtQDIIMkwyFDFwMGQzBC1UL2ApMCrIJDQlcCKAH2wYMBjUFVQRuA4ACjQGWAJ7/pf6s/bf8x/ve"
            + "+v35Jvla+Jr35/ZD9q31KPW19FT0CPTR87PzsPPI8//zVfTO9Gj1JfYE9wP4Iflb+qv7Dv1//vb/"
            + "bgHhAkgEnwXeBgIIBwnqCaoKRAu6Cw0MPAxMDD4MFQzUC30LEwuYCg4KdwnTCCUIbAepBt0FCAUr"
            + "BEYDXAJsAXkAhf+Q/pz9rPzB+9z6APou+Wf4rPf+9l72zvVO9eD0hfQ+9A309fP28xP0TvSo9CP1"
            + "vvV89ln3Vvhw+aT67vtJ/bD+HQCKAfICTgSZBc4G6AfjCL4JdgoLC3wLywv5CwcM+QvQC5ALOgvS"
            + "ClkK0Qk8CZsI7wc4B3gGrgXcBAEEIAM5Ak0BXgBt/3z+jf2h/Lv72/oE+jb5dPi+9xX3e/bv9XX1"
            + "DPW29HT0SfQ19Dv0XfSc9Pn0dvUT9tD2rPen+L356/ou/IH93/5CAKUBAgNTBJMFvQbNB8AIkwlE"
            + "CtMKQAuLC7cLxAu1C40LTQv5CpMKHAqWCQMJZAi6BwYHRwaABbAE2QP7AhcCLgFDAFb/av5//Zf8"
            + "tfva+gj6P/mC+ND3LfeX9hH2nPU49ef0qvSE9HX0gPSm9Oj0SPXH9WX2Ivf99/T4Bvov+2z8t/0M"
            + "/2UAvgEQA1YEjAWsBrMHnQhoCRMKnAoFC00LdguCC3MLSwsMC7kKVArfCVwJywguCIYH1AYYBlMF"
            + "hgSxA9YC9QEQASgAQP9X/nH9jvyx+9r6DPpJ+ZD45PdF97T2M/bC9WP1GPXg9L/0tfTE9O30M/WW"
            + "9Rb2tfZx90v4QPlN+nH7pvzq/Tb/hgDVAR0DWQSEBZsGmAd6CD4J4wlnCssKEAs3C0ILMgsKC80K"
            + "ewoYCqQJIgmUCPkHUwejBukFJwVcBIsDsgLVAfMADwAr/0b+ZP2F/K372/oS+lP5n/j391330fZV"
            + "9un1j/VI9Rb1+fTz9Ab1NPV89eH1Y/YC9773lviI+ZH6sPvf/Bv+X/+lAOoBKANbBHwFiQZ+B1gI"
            + "FQmzCTMKkwrVCvoKAwvzCssKjgo+CtwJagnqCF0IxQchB3MGvAX8BDQEZQOPArUB1wD4/xb/Nv5Y"
            + "/X78qfvc+hj6Xfmu+Av4dvfv9nf2EPa79Xn1S/Uy9TH1SPV59cT1K/av9k73Cfjf+M750/rs+xX9"
            + "Sf6F/8IA/gEzA1wEdAV4BmQHNwjtCIUJ/wlcCpsKvgrGCrUKjgpRCgIKoQkxCbMIKAiRB/AGRAaP"
            + "BdEEDARAA20ClgG8AOD/A/8m/kz9d/yn+976Hvpo+b74IPiP9wz3mvY39uf1qfWA9Wv1bvWJ9b31"
            + "C/Z09vj2mPdS+Cb5EvoT+yb8SP12/qn/3gARAjwDXARrBWYGSwcWCMUIWAnNCSYKYgqDCooKeQpS"
            + "ChYKxwloCfkIfQj0B18HvwYWBmMFqATlAxsDTAJ4AaEAyf/w/hf+Qv1w/KX74fol+nT5zvg0+Kj3"
            + "Kve89l72EvbZ9bT1pPWq9cj1//VQ9rr2QPff95n4avlT+lD7Xvx6/aD+zP/4ACICRANbBGEFVQYx"
            + "B/UHnggrCZ0J8gkrCkoKUAo+ChcK3AmOCTAJwwhICMAHLQeQBugFOAV/BL8D+AIsAlsBiACz/93+"
            + "Cf44/Wv8o/vk+i36gPnf+En4wvdJ99/2hvY+9gn26PXc9eb1B/ZB9pP2APeG9yX43fit+ZL6ivuT"
            + "/Kn9yP7s/xEBMgJMA1oEWAVDBhgH1Qd4CAAJbQm+CfUJEgoXCgUK3QmjCVYJ+QiNCBQIjgf9BmEG"
            + "vAUOBVcEmgPWAgwCPwFvAJ7/zP78/S79Zvyj++f6NfqN+fD4X/jc92f3Afet9mn2OPYb9hP2IPZF"
            + "9oH21vZD98r3afgf+e35z/rD+8f81v3v/goAKAFBAlIDWAROBTEG/wa1B1II1Qg+CYwJwAnbCd8J"
            + "zAmlCWsJHwnDCFkI4QddB80GNAaQBeQEMAR1A7QC7gEkAVcAif+7/u/9Jv1h/KP77Po++pr5Afl1"
            + "+Pb3hfck99P2lPZn9k72SfZa9oH2wPYW94X3DPiq+GD5K/oJ+/n7+PwC/hP/KAA9AU4CWANVBEMF"
            + "HwbmBpYHLQisCBAJWwmNCaYJqQmVCW4JNAnpCI4IJQivBywHnwYHBmYFvAQKBFIDkwLQAQkBPwB2"
            + "/6v+4/0e/V38o/vw+kf6p/kT+Yv4EPik90f3+va/9pb2gPZ/9pP2vfb+9lb3xfdM+Or4nvln+kL7"
            + "Lvwn/Sv+Nv9EAFEBWwJcA1IEOAUNBs0GdwcJCIMI4wgrCVoJcglzCV8JOAn+CLQIWgjyB30H/QZx"
            + "BtsFPAWUBOUDLwNzArMB7wApAGP/nP7Y/Rb9Wvyk+/b6UPq1+SX5ofgq+ML3afch9+r2xPay9rT2"
            + "y/b49jr3lPcE+Iv4KPnb+aH6eftg/FX9U/5X/14AZAFmAmADTgQtBfsFtQZYB+UHWgi3CPwIKQk/"
            + "CT8JKwkDCcoIgAgnCMEHTQfOBkQGsAUTBW0EwAMNA1QClwHWABMAUf+O/s39EP1Y/Kb7+/pa+sP5"
            + "N/m3+EX44feM90f3FPfy9uT26fYC9zH3dvfR90L4yPhl+RX62fqu+5H8gP15/nf/dwB2AXECYwNK"
            + "BCIF6QWcBjsHwgczCIwIzgj4CA0JDAn3CNAIlwhOCPYHkAceB6AGGAaGBesERwSdA+wCNgJ7Ab4A"
            + "//8//4D+w/0K/VX8qPsB+2T60flJ+c74YPgA+K/3bvc+9yD3FPcc9zj3avew9wz4ffgE+Z/5TvoP"
            + "++D7wPyq/Z3+lf+OAIcBegJlA0UEFgXXBYQGHQegBwwIYgihCMkI3AjaCMUInQhkCBwIxQdgB/AG"
            + "cwbtBVwFwwQiBHoDzAIYAmEBpgDr/y//c/66/QT9VPyq+wj7b/rg+Vz55fh6+B740feU92f3TfdE"
            + "90/3bveh9+n3Rvi4+D752PmF+kT7Evzt/NL9wP6y/6UAlgGDAmcDQAQLBcUFbAYAB34H5gc5CHQI"
            + "mwisCKkIkwhsCDMI6weVBzIHwgZIBsIFNAWdBP4DWAOsAvwBRwGQANj/H/9n/rH9//xT/K37D/t6"
            + "+u/5b/n8+JX4Pfjz97r3kfd593T3gfei99f3Ifh++PH4d/kQ+rv6d/tB/Bj9+f3h/s3/ugClAYsC"
            + "aAM6BP8EswVVBuMGXQfBBxAISQhtCH0IeQhjCDsIAwi8B2YHBAeWBhwGmQUMBXcE2gM3A44C4AEu"
            + "AXkAxf8P/1v+qf37/FP8sfsX+4X6/vmC+RP5sPhb+Bb43/e696X3o/ez99b3DfhX+Lb4KPmu+UX6"
            + "7/qo+2/8Qv0e/gH/5//OALIBkgJpAzQE8gShBT0GxwY8B50H6AcfCEEITwhKCDMICwjUB40HOAfX"
            + "BmoG8gVwBeUEUgS4AxYDcALEARUBZACz/wH/UP6h/ff8U/y1+x77kfoO+pb5KvnL+Hr4OPgF+OL3"
            + "0ffR9+P3CfhB+I347Phe+eP5evoh+9f7m/xq/UH+H/8AAOAAvwGYAmkDLgTmBI8FJgarBhwHeQfB"
            + "B/UHFggiCBwIBQjdB6UHXwcLB6sGPwbJBUkFvwQuBJYD9wJTAqoB/gBQAKH/8/5F/pv99PxT/Ln7"
            + "Jvud+h76qflB+eb4mPhZ+Cr4Cvj89/73E/g6+HT4wfgh+ZP5F/qs+lH7BfzF/JD9Y/48/xYA8gDL"
            + "AZ0CaAMnBNoEfQUPBo8G/AZWB5sHzQfrB/YH8AfYB68HeAcyB98GgAYVBqAFIgWaBAsEdQPYAjYC"
            + "kAHnADwAkf/l/jv+lP3x/FT8vvsv+6n6Lvq9+Vj5Afm3+Hv4T/gy+Cb4K/hC+Gv4p/j0+FT5xvlK"
            + "+t36gfsy/O/8tf2E/lj/LQADAdUBogJnAyAEzQRrBfgFdAbdBjMHdgelB8EHywfEB6sHgwdLBwYH"
            + "tAZWBuwFeQX8BHYE6QNUA7oCGwJ3AdEAKQCB/9j+Mv6O/e/8VvzD+zj7tvo++tH5cPkc+dX4nPhz"
            + "+Fn4UPhY+HH4m/jY+Cb5h/n4+Xv6Dfuu+1z8Fv3Z/aP+cv9CABIB3wGmAmUDGQTBBFkF4gVZBr4G"
            + "EQdRB34HmAehB5gHfwdXByAH2waKBiwGxAVSBdYEUgTHAzUDnQIAAl8BuwAWAHH/zP4p/on97vxY"
            + "/Mj7QfvD+k765fmH+Tb58/i++Jf4gPh6+IP4nvjK+Aj5V/m4+Sn6q/o7+9r7hvw8/fv9wf6L/1YA"
            + "IQHoAaoCYwMSBLQESAXMBT8GoAbwBi0HVwdwB3gHbgdVBywH9QaxBmAGBAadBSwFsgQwBKYDFgOA"
            + "AuYBRwGnAAQAY//B/iH+hP3s/Fr8zvtL+9D6X/r5+Z/5UfkR+d/4u/in+KL4rvjL+Pn4N/mH+ej5"
            + "WfrZ+mj7Bfyu/GH9HP7e/qP/aQAvAfEBrQJhAwoEpwQ2BbUFJQaDBs8GCQcyB0kHTwdFBysHAgfL"
            + "BogGNwbcBXYFBwWOBA4EhgP4AmQCzAExAZMA9P9V/7b+Gf6A/ez8XfzU+1T73fpw+g36tvls+S/5"
            + "//je+M34y/jZ+Pf4Jvlm+bb5FvqH+gb7lPsv/NX8hP08/vn+uv97ADwB+AGvAl4DAgSaBCQFoAUL"
            + "BmUGrwbmBg0HIgcnBxwHAgfZBqIGXwYQBrUFUAXiBGsE7ANmA9oCSQKzARoBfwDk/0f/rP4S/nz9"
            + "6/xg/Nv7Xvvq+oD6IfrO+Yb5TPkg+QH58vjy+AL5IvlS+ZP55PlE+rT6Mvu++1f8+vyn/Vv+FP/Q"
            + "/4wASAH/AbECWwP6A40EEwWKBfIFSQaPBsQG6Qb9BgAH9AbaBrEGegY3BukFjwUrBb4ESQTMA0gD"
            + "vgIvApsBBQFsANT/Ov+i/gz+ef3r/GP84vtp+/j6kfo1+uX5oflp+UD5JPkX+Rn5K/lN+X75v/kQ"
            + "+nH64Ppd++f7fvwe/cj9eP4t/+X/nABTAQYCsgJXA/EDgAQCBXUF2QUsBnAGowbFBtgG2gbOBrIG"
            + "iQZTBhAGwgVqBQcFmwQnBKwDKgOiAhUChAHwAFoAxP8u/5j+Bv52/ez8Z/zp+3P7Bvui+kr6/Pm7"
            + "+Yf5X/lG+Tz5QPlU+Xb5qfnr+Tz6nPoK+4f7D/yj/EH95/2U/kX/+f+sAF4BDAKzAlMD6QNzBPAE"
            + "YAXABREGUQaCBqMGswa1BqcGjAZiBiwG6gWdBUUF5AR5BAcEjQMNA4cC/AFtAdwASQC2/yL/kP4A"
            + "/nT97fxr/PH7fvsU+7T6XvoU+tX5o/l/+Wj5YPlm+Xv5n/nT+RX6Z/rG+jT7r/s2/Mj8Y/0G/q/+"
            + "XP8LALoAZwERArQCTwPgA2YE3wRLBacF9QUzBmIGgAaQBpAGggZmBjwGBwbFBXgFIQXBBFgE5wNv"
            + "A/ACbALkAVcByAA4AKj/F/+I/vv9cv3u/HD8+PuJ+yL7xfpy+iv67/nA+Z75ivmD+Yv5ovnH+fz5"
            + "P/qQ+vD6XfvW+1v86/yD/SP+yf5y/x0AyABxARUCtAJKA9cDWQTOBDYFjwXaBRYGQgZfBm0GbAZd"
            + "BkEGFwbiBaAFVAX+BJ8ENwTIA1ED1AJSAswBQgG2ACgAmv8M/4D+9v1w/e/8dPwA/JT7MPvW+ob6"
            + "QvoJ+t35vfmr+af5sPnI+e/5JPpn+rn6GPuE+/z7f/wN/aP9QP7i/oj/LgDVAHkBGQKzAkUDzgNM"
            + "BL0EIQV4BcAF+QUjBj4GSwZJBjkGHAbzBb0FfQUxBdwEfgQXBKkDNAO5AjkCtQEtAaMAGACN/wL/"
            + "ef7y/W/98fx5/Aj8n/s/++j6m/pZ+iP6+fnc+cz5yfnU+e75FvpL+o/64Po/+6r7Ifyj/C79wf1b"
            + "/vr+nP8+AOEAgQEdArMCQAPFAz4ErAQNBWAFpgXcBQQGHgYpBiYGFgb5Bc8FmgVZBQ8FugRdBPgD"
            + "iwMYA58CIQKfARkBkgAJAIH/+P5y/u79b/30/H/8Efyr+037+fqv+nD6PPoV+vr57Pnr+fj5E/o7"
            + "+nL6tvoH+2X7z/tF/MX8Tv3e/XX+Ef+v/04A7ACIASACsQI7A7sDMQSbBPkESQWMBcAF5gX+BQgG"
            + "BAbzBdYFrAV3BTcF7QSaBD0E2QNuA/wChQIJAokBBgGBAPv/df/v/mz+6/1u/fb8hfwZ/Lb7XPsK"
            + "+8P6h/pW+jD6GPoM+g36G/o3+mH6mPrc+i37ivv0+2j85vxt/fv9j/4n/8L/XAD3AI8BIgKwAjUD"
            + "sgMkBIsE5QQzBXIFpQXJBd8F6AXjBdIFtAWKBVUFFQXMBHkEHgS7A1ID4QJsAvIBdAHzAHAA7f9p"
            + "/+f+Zv7o/W79+fyK/CL8wvtq+xz71/qd+m/6TPo1+iv6Lvo++lv6hfq9+gH7Uvuv+xf8ivwG/Yr9"
            + "Fv6n/jz/0/9qAAEBlQElAq4CMAOoAxcEegTSBBwFWQWJBawFwAXIBcIFsAWSBWgFNAX0BKwEWgQA"
            + "BJ4DNgPHAlMC2wFfAeEAYADg/1//3v5g/uX9bv39/JH8K/zO+3n7Lfvr+rT6iPpn+lL6SvpO+mD6"
            + "fvqp+uH6Jft2+9L7Ofyr/CX9p/0w/r7+UP/k/3cACwGbASYCrAIqA58DCgRqBL4EBgVBBW8FjwWj"
            + "BakFogWQBXEFRwUTBdQEjAQ7BOIDggMbA64CPALFAUsBzwBRANP/VP/X/lv+4/1v/QD9l/w1/Nr7"
            + "iPs++//6yvqg+oL6b/po+m76gfqg+sz6BPtJ+5n79Ptb/Mr8Q/3D/Ur+1f5k//T/hAATAaABKAKp"
            + "AiQDlQP9A1oEqwTwBCkFVAVzBYUFigWDBXAFUQUnBfMEtQRtBB0ExQNmAwADlQIkArABOAG+AEIA"
            + "x/9K/9D+V/7h/XD9BP2d/D785vuW+1D7E/vg+rn6nPqL+of6jvqi+sL67von+2v7u/sW/Hv86fxg"
            + "/d79Yv7r/nb/AwCQABwBpAEpAqcCHQOLA/ADSgSYBNsEEQU7BVgFaAVsBWQFUAUxBQcF0wSWBE8E"
            + "AASpA0sD5gJ8Ag4CmwElAa0ANAC7/0H/yf5T/uD9cf0I/aT8R/zy+6X7Yfsn+/f60fq2+qf6pPqt"
            + "+sL64/oQ+0n7jfvd+zf8m/wH/Xz9+P16/v/+iP8RAJsAJAGpASkCpAIXA4ID4wM6BIUExQT5BCEF"
            + "PQVMBU8FRgUyBRIF6QS1BHcEMQTjA40DMAPNAmUC+AGHARMBnQAmAK//OP/C/k/+3/1z/Qz9q/xR"
            + "/P77tPty+zr7DPvp+tD6w/rB+sv64foD+zH7avuu+/37Vvy5/CX9mP0R/pD+E/+Z/x8ApgArAawB"
            + "KQKgAhADeAPWAyoEcwSwBOIECAUiBTAFMgUoBRQF9ATKBJYEWgQUBMYDcgMWA7QCTgLiAXQBAgGO"
            + "ABkApP8w/7z+TP7e/XX9Ef2y/Fv8C/zD+4T7Tvsi+wH76vre+t766voA+yP7UfuK+877Hfx1/Nf8"
            + "Qf2y/Sr+pv4n/6r/LACwADEBsAEpAp0CCgNuA8kDGgRgBJwEzATwBAgFFQUWBQsF9gTWBKwEeQQ9"
            + "BPgDqwNXA/0CnAI3As4BYQHxAH8ADACa/yj/t/5J/t79d/0V/br8ZfwX/NL7lfth+zj7GPsD+/n6"
            + "+/oH+x/7Qvtw+6r77vs8/JP89Pxc/cz9Qf68/jn/uf85ALkAOAGzASkCmQIDA2QDvAMKBE4EhwS1"
            + "BNgE7gT6BPoE7wTZBLkEjwRcBCAE3AOQAz0D5AKFAiECuQFOAeAAcAAAAJD/IP+y/kb+3f15/Rr9"
            + "wfxv/CT84fum+3X7Tfsv+xz7FPsW+yT7Pfth+4/7yfsM/Fr8sfwQ/Xf95f1Y/tD+S//I/0UAwgA9"
            + "AbUBKAKVAvwCWgOvA/sDPARzBJ8EwATVBN8E3wTTBL0EnQRzBEAEBATBA3YDJAPMAm4CDAKmATwB"
            + "0ABiAPX/hv8Z/63+Q/7e/Xz9IP3J/Hn8MPzv+7f7iPti+0b7Nfsu+zL7Qfta+377rfvn+yr8d/zN"
            + "/Cv9kf39/W7+5P5c/9f/UQDLAEMBtwEnApEC9AJQA6ID7AMrBGAEiQSoBL0ExgTEBLgEoQSBBFcE"
            + "JATpA6YDXAMLA7QCWAL3AZMBKwHBAFUA6v99/xL/qP5B/t79f/0l/dH8g/w9/P77yPub+3f7XftN"
            + "+0j7Tftd+3f7nPvL+wT8SPyU/On8Rv2q/RT+g/72/m3/5P9cANMASAG5ASYCjQLtAkYDlgPcAxkE"
            + "TAR0BJIEpASsBKoEnQSGBGUEOwQJBM4DjANDA/MCnQJCAuMBgAEaAbIASADf/3X/C/+k/kD+3/2C"
            + "/Sr92fyN/En8DfzZ+677jPt0+2X7Yftn+3j7k/u4++j7Ifxk/LD8BP1f/cL9Kv6Y/gn/fP/y/2YA"
            + "2gBMAbsBJAKJAuYCPAOJA80DCAQ5BF8EewSMBJMEkASCBGsESgQhBO8DtANzAyoD2wKHAi0CzwFu"
            + "AQoBowA8ANT/bP8F/6H+Pv7g/YX9MP3h/Jj8Vvwc/Or7wfug+4r7fft6+4L7k/uv+9X7BPw9/ID8"
            + "y/we/Xn92v1A/qv+Gv+M//7/cADhAFABvAEjAoQC3wIyA30DvgP3AyYESgRlBHUEewR2BGgEUQQw"
            + "BAYE1QObA1oDEgPEAnECGQK8AVwB+gCVAC8Ayv9k/wD/nf49/uH9if02/en8ovxi/Cr8+vvT+7X7"
            + "oPuU+5P7m/uu+8r78Psg/Fn8m/zl/Dj9kf3w/VX+v/4r/5r/CQB5AOgAVAG9ASECfwLXAigDcAOw"
            + "A+YDEwQ2BE8EXgRjBF4ETwQ3BBYE7QO7A4IDQQP7Aq4CXAIFAqoBSwHrAIgAJADB/13/+v6a/jz+"
            + "4v2N/Tz98fys/G/8OfwL/OX7yfu1+6z7q/u1+8j75fsL/Dv8dPy1/P/8UP2o/Qb+av7R/jv/qP8U"
            + "AIIA7gBXAb0BHwJ6AtACHgNkA6ED1QMABCIEOQRHBEsERQQ2BB4E/QPUA6IDaQMqA+QCmAJHAvEB"
            + "mAE7AdwAewAZALj/Vv/2/pf+PP7k/ZH9Qv35/Lf8e/xH/Bv8+Pvd+8v7wvvD+8374fv/+yb8VfyO"
            + "/M/8GP1o/b/9HP59/uP+S/+1/x8AigDzAFoBvQEcAnUCyAIUA1cDkwPFA+4DDgQkBDEENAQtBB4E"
            + "BQTkA7sDigNSAxMDzQKCAjIC3gGGASsBzQBuAA4Ar/9P//H+lf48/ub9lf1I/QL9wfyI/Fb8LPwK"
            + "/PD74PvZ+9v75vv6+xj8P/xv/Kj86Pwx/YD91v0x/pD+9P5a/8L/KgCSAPkAXQG+ARoCcALAAgkD"
            + "SwOEA7UD3AP6Aw8EGwQdBBYEBgTtA8wDowNyAzoD/AK3Am0CHwLMAXUBGwG/AGIABACm/0n/7f6T"
            + "/jv+6P2Z/U/9Cv3M/JX8ZPw8/Bz8BPz1++/78vv++xP8MfxZ/In8wfwB/Uj9l/3r/UX+o/4E/2n/"
            + "zv80AJkA/gBfAb0BFwJrArkC/wI/A3YDpQPKA+cD+wMFBAcE/wPuA9UDtAOLA1sDIwPmAqICWQIL"
            + "AroBZAEMAbIAVgD7/57/Q//p/pH+PP7q/Z39Vf0T/df8ofxz/Ez8LfwX/An8BPwI/BX8K/xK/HL8"
            + "ofzZ/Bn9YP2t/QD+WP61/hT/d//a/z0AoAACAWEBvQEUAmUCsQL1AjMDaAOVA7kD1APnA/AD8QPo"
            + "A9cDvgOdA3QDRAMNA9ACjQJFAvkBqAFUAf0ApQBLAPH/l/89/+X+j/48/u39ov1c/Rv94fyu/IH8"
            + "XPw//Cr8Hvwa/B/8LfxD/GL8ivy6/PH8MP12/cL9FP5r/sb+JP+E/+X/RgCnAAYBYwG8ARECYAKp"
            + "AuwCJwNaA4UDqAPCA9MD2wPbA9IDwQOnA4YDXQMuA/cCuwJ5AjIC5gGXAUQB7wCYAEAA6P+P/zj/"
            + "4v6O/j3+8P2n/WP9JP3s/Lr8j/xs/FD8Pfwy/C/8NfxD/Fr8evyh/NH8CP1H/Yz91/0o/n3+1v4z"
            + "/5H/8P9PAK0ACgFlAbsBDQJaAqEC4gIbA0wDdgOXA68DvwPHA8YDvAOrA5EDcANHAxgD4gKmAmUC"
            + "HwLUAYYBNQHiAIwANQDf/4n/M//e/oz+Pv7y/av9af0t/fb8xvyd/Hz8YfxP/EX8RPxK/Fr8cfyR"
            + "/Ln86Pwf/V39of3s/Tv+j/7n/kH/nf/6/1cAswAOAWYBugEKAlUCmQLYAg8DPwNmA4YDnQOsA7MD"
            + "sQOnA5UDewNaAzEDAgPNApICUgIMAsMBdgEmAdQAgAArANf/gv8u/9z+jP4//vX9sP1w/Tb9Af3T"
            + "/Kv8i/xy/GL8WfxY/GD8b/yH/Kf8z/z//DX9c/22/f/9Tv6g/vb+T/+p/wMAXgC5ABEBZwG5AQYC"
            + "TwKSAs4CAwMxA1cDdQOMA5kDnwOdA5IDgANmA0QDHAPtArkCfgI/AvoBsgFnARgBxwB1ACIAz/98"
            + "/yn/2f6L/kD++f22/Xf9Pv0M/d/8ufya/IP8dPxs/Gz8dfyF/J38vvzm/BX9S/2I/cr9E/5g/rH+"
            + "Bf9c/7T/DQBmAL4AFAFnAbcBAwJJAooCxAL3AiQDSANlA3oDhwOMA4gDfQNrA1EDLwMHA9kCpQJr"
            + "AiwC6QGiAVcBCgG7AGoAGADH/3b/Jf/X/ov+Qf78/bv9fv1H/Rb96/zH/Kr8lPyF/H/8gPyJ/Jr8"
            + "s/zT/Pv8Kv1g/Zz93v0l/nH+wf4U/2n/v/8WAG0AwwAXAWgBtgH/AUMCggK6AuwCFgM6A1UDaQN1"
            + "A3kDdQNpA1YDPAMbA/MCxQKRAlgCGgLYAZIBSQH9AK8AXwAPAMD/cP8h/9X+iv5D/v/9wP2F/VD9"
            + "If33/NX8ufyk/Jf8kfyT/J38r/zI/On8EP0//XX9sP3x/Tf+gv7Q/iL/df/K/x4AcwDHABkBaAG0"
            + "AfsBPQJ6ArAC4AIJAysDRQNYA2MDZgNhA1UDQgMoAwcD3wKxAn4CRgIJAscBggE6Ae8AowBVAAYA"
            + "uf9r/x7/0/6K/kX+A/7F/Y39Wf0r/QP94vzI/LT8qPyk/Kf8sfzD/N38/fwl/VT9if3E/QT+Sf6S"
            + "/t/+L/+B/9T/JgB5AMsAGwFoAbIB9wE3AnICpwLVAv0CHQM2A0cDUQNUA04DQgMuAxQD8wLMAp4C"
            + "bAI0AvcBtwFzASwB4wCYAEsA//+y/2b/G//R/or+R/4H/sv9lP1i/Tb9D/3w/Nb8xPy5/Lb8ufzF"
            + "/Nf88fwS/Tn9aP2c/db9Fv5a/qL+7v48/4z/3v8uAH8AzwAdAWgBsAHzATECagKdAsoC8AIPAyYD"
            + "NwNAA0EDPAMvAxsDAQPgArgCjAJZAiIC5wGnAWQBHwHWAI0AQgD3/6z/Yf8X/9D+i/5J/gv+0P2b"
            + "/Wv9QP0b/f385fzU/Mr8x/zM/Nj86/wF/Sb9Tf17/a/96f0o/mv+sv78/kn/l//n/zYAhQDTAB8B"
            + "aAGtAe8BKwJiApQCvwLjAgEDFwMnAy8DMAMqAxwDCAPuAs0CpgJ5AkgCEQLWAZgBVgERAcsAggA4"
            + "AO//pv9c/xX/z/6L/kv+D/7W/aL9dP1K/Sf9Cv30/OT82/zZ/N786vz+/Bj9Of1h/Y79wv37/Tn+"
            + "e/7B/gn/Vf+i//D/PQCKANYAIAFnAasB6gElAloCigK0AtcC8wIIAxcDHgMeAxgDCgP2AtsCugKU"
            + "AmgCNgIBAscBiQFIAQUBvwB4ADAA6P+g/1j/Ev/O/oz+Tv4T/tz9qv18/VX9M/0X/QL98/zr/Or8"
            + "8Pz9/BH9K/1M/XT9of3U/Qz+Sf6K/s/+F/9g/6z/+P9DAI8A2QAhAWcBqAHmAR8CUgKBAqkCygLl"
            + "AvoCBwMOAw0DBgP4AuQCyQKoAoICVgIlAvABtwF6ATsB+AC0AG4AJwDh/5r/VP8Q/83+jf5Q/hf+"
            + "4v2x/YX9X/0//ST9EP0C/fv8+/wC/Q/9I/0+/V/9hv2z/eb9Hf5Z/pn+3f4j/2z/tv8AAEoAlADc"
            + "ACIBZgGmAeEBGQJLAncCngK+AtgC6wL4Av0C/AL1AuYC0gK3ApYCcAJFAhUC4AGoAWwBLQHsAKkA"
            + "ZAAfANr/lf9R/w7/zf6O/lP+G/7n/bj9jv1p/Ur9Mf0e/RH9C/0M/RP9If01/VD9cf2Y/cX99/0u"
            + "/mn+qP7r/jD/d/+//wcAUACYAN8AIwFlAaMB3QESAkMCbgKTArICywLdAukC7gLsAuQC1QLAAqYC"
            + "hQJfAjQCBQLRAZkBXgEhAeAAngBbABcA1P+Q/03/DP/M/o/+Vv4f/u39wP2X/XT9Vv0+/Sz9IP0b"
            + "/Rz9JP0y/Uf9Yv2D/ar91v0I/j7+eP62/vj+O/+B/8j/DgBWAJwA4QAkAWMBoAHYAQwCOwJlAogC"
            + "pgK+As8C2gLeAtwC0wLEAq8ClAJ0Ak8CJAL1AcIBiwFRARQB1QCUAFIADwDO/4v/Sv8K/8z+kf5Z"
            + "/iT+8/3H/aD9fv1h/Ur9Of0v/Sr9LP00/UP9WP1z/ZT9u/3n/Rj+Tf6H/sT+BP9H/4v/0f8VAFsA"
            + "oADjACQBYgGdAdQBBgIzAlsCfgKaArECwQLLAs8CzALDArQCnwKEAmQCPgIUAuYBswF9AUQBCAHK"
            + "AIoASgAIAMj/h/9H/wj/zP6S/lz+KP75/c/9qf2I/Wz9V/1H/T39Of08/UX9VP1p/YT9pf3M/ff9"
            + "KP5d/pX+0v4R/1L/lf/Z/xwAYACjAOUAJAFhAZoBzwEAAiwCUgJzAo8CpAKzAr0CvwK8ArMCowKO"
            + "AnMCUwIuAgUC1wGlAXABNwH8AL8AgQBBAAEAwv+D/0T/B//M/pT+X/4t/v/91v2x/ZL9d/1j/VT9"
            + "S/1I/Uv9Vf1k/Xr9lf22/dz9B/43/mz+o/7f/h3/Xf+e/+H/IwBlAKcA5wAkAV8BlgHKAfkBJAJJ"
            + "AmkCgwKYAqYCrgKxAq0CowKTAn4CYwJDAh8C9QHIAZcBYgErAfEAtQB4ADkA/P+9/3//Qf8G/83+"
            + "lv5i/jL+Bf7d/br9nP2D/W/9Yf1Z/Vf9W/1l/XT9iv2l/cb97P0X/kb+ev6x/uv+KP9n/6f/6P8p"
            + "AGoAqgDoACQBXQGTAcUB8wEcAkACXwJ4AosCmQKgAqICngKUAoQCbgJUAjQCEALnAboBiQFVAR8B"
            + "5gCrAG8AMgD1/7j/e/8//wX/zf6Y/mX+Nv4L/uX9w/2l/Y39e/1u/Wf9Zf1q/XT9hP2a/bX91v38"
            + "/Sb+Vf6I/r7+9/4z/3H/sP/w/y8AbgCtAOkAJAFbAZABwAHtARQCNwJVAm0CfwKMApMClAKPAoQC"
            + "dAJfAkQCJQIBAtgBrAF8AUkBEwHbAKEAZgAqAO//s/93/z3/BP/O/pr+af47/hL+7P3L/a/9mP2H"
            + "/Xv9dP10/Xn9g/2U/ar9xf3m/Qv+Nf5j/pb+y/4D/z7/e/+4//f/NAByAK8A6gAjAVkBjAG7AeYB"
            + "DQIuAksCYgJzAn8ChQKGAoACdgJlAlACNQIWAvIBygGeAW8BPQEIAdEAmABeACMA6f+u/3T/O/8E"
            + "/87+nP5s/kD+GP7z/dT9uf2j/ZL9h/2C/YL9h/2S/aP9uf3U/fX9Gv5E/nH+o/7X/g//SP+E/8D/"
            + "/f86AHYAsgDrACMBVwGJAbcB4AEFAiYCQQJXAmcCcgJ4AngCcgJnAlcCQQInAgcC5AG8AZEBYgEx"
            + "Af0AxwCPAFYAHADj/6r/cf85/wP/z/6e/nD+Rf4e/vv93P3D/a79nv2U/Y/9j/2V/aH9sv3I/eP9"
            + "BP4p/lL+f/6w/uP+Gv9T/43/yP8DAD8AegC0AOwAIgFVAYUBsgHaAf4BHQI3AkwCXAJmAmsCagJk"
            + "AlkCSAIyAhgC+QHWAa8BhAFWASUB8gC9AIYATgAWAN7/pv9u/zj/A//Q/qD+c/5K/iT+Av7l/cz9"
            + "uP2p/aD9nP2d/aP9r/3A/df98v0S/jf+YP6M/rz+7/4l/1z/lf/P/wkAQwB9ALYA7QAhAVMBggGt"
            + "AdQB9gEUAi0CQQJQAloCXgJdAlYCSwI6AiQCCgLrAcgBogF4AUoBGgHoALMAfgBHAA8A2f+i/2v/"
            + "Nv8D/9H+o/53/k/+Kv4J/u391v3D/bX9rP2o/ar9sf29/c/95f0A/iD+Rf5t/pn+yP76/i//Zv+e"
            + "/9f/DwBIAIAAuADtACABUQF+AagBzQHvAQwCJAI3AkUCTgJRAlACSQI9AiwCFgL8Ad4BuwGVAWsB"
            + "PwEPAd4AqgB1AEAACQDU/57/af81/wP/0/6l/nv+VP4w/hH+9v3f/c39wP24/bX9t/2//cv93f3z"
            + "/Q7+Lv5S/nr+pf7U/gX/Of9v/6b/3f8UAEwAgwC5AO0AHwFOAXoBowHHAecBAwIaAi0COgJCAkUC"
            + "QwI8Ai8CHgIJAu8B0AGuAYgBXwEzAQUB1AChAG0AOQADAM//mv9m/zT/A//U/qj+f/5Z/jb+GP7+"
            + "/ej91/3L/cT9wf3E/cz92f3q/QH+HP48/l/+h/6y/uD+EP9D/3j/rf/k/xoAUACGALsA7QAeAUwB"
            + "dgGeAcEB4AH7ARECIgIvAjYCOQI2Ai8CIgIRAvwB4gHDAaIBfAFUASgB+gDKAJkAZgAyAP//y/+X"
            + "/2T/M/8D/9b+q/6D/l7+Pf4f/gb+8f3h/db9z/3N/dH92f3m/fj9Dv4q/kn+bP6T/r3+6/4b/0z/"
            + "gP+1/+r/HwBUAIkAvADtAB0BSQFzAZkBuwHZAfMBCAIYAiQCKwItAioCIgIVAgQC7gHVAbcBlQFw"
            + "AUgBHQHwAMEAkABeACwA+f/G/5T/Yv8y/wP/1/6t/ob+Y/5D/ib+Dv76/ev94P3a/dn93f3m/fP9"
            + "Bf4c/jf+Vv55/p/+yf72/iX/Vv+I/7z/8P8kAFgAiwC9AO0AGwFHAW8BlAG1AdIB6gH/AQ4CGQIg"
            + "AiECHgIVAgkC9wHiAcgBqgGJAWUBPQETAeYAuACIAFcAJQD0/8L/kf9g/zH/BP/Z/rD+iv5o/kn+"
            + "Lv4W/gP+9f3r/eb95f3p/fL9AP4S/in+Q/5i/oX+q/7U/gD/Lv9e/5D/w//2/ygAWwCNAL4A7QAa"
            + "AUQBawGPAa4BygHiAfYBBQIPAhUCFQISAgkC/AHrAdUBvAGeAX0BWQEyAQkB3QCvAIAAUAAfAO//"
            + "vv+O/1//Mf8F/9v+s/6O/m3+T/41/h7+DP7//fX98f3x/fX9//0M/h/+Nf5Q/m/+kf62/t/+Cv84"
            + "/2f/mP/J//z/LQBfAJAAvwDtABgBQQFnAYkBqAHDAdoB7QH7AQUCCgIKAgYC/QHwAd8ByQGwAZIB"
            + "cgFOASgB/wDUAKcAeQBJABoA6/+7/4v/Xf8w/wX/3P62/pL+cv5V/jz+Jv4V/gj+AP78/fz9Af4L"
            + "/hn+K/5C/lz+ev6c/sL+6v4U/0H/b/+f/9D/AAAxAGIAkQDAAOwAFwE+AWMBhAGiAbwB0gHkAfIB"
            + "+gH/Af8B+gHxAeQB0wG9AaQBhwFnAUQBHgH1AMsAnwBxAEMAFADm/7f/if9c/zD/Bv/e/rn+lv53"
            + "/lv+Q/4u/h7+Ev4K/gb+B/4N/hb+Jf43/k7+aP6G/qj+zP70/h7/Sv93/6b/1v8FADUAZQCTAMAA"
            + "7AAVATsBXwF/AZwBtQHKAdsB6AHwAfQB9AHvAeYB2AHHAbEBmAF8AVwBOQEUAewAwgCXAGoAPQAP"
            + "AOL/tP+H/1v/MP8H/+D+vP6b/nz+Yf5K/jb+Jv4b/hT+Ef4S/hj+Iv4w/kP+Wf50/pL+s/7X/v7+"
            + "J/9S/3//rf/c/woAOQBnAJUAwQDrABMBOAFbAXoBlgGuAcMB0wHfAecB6gHpAeQB2gHNAbsBpgGN"
            + "AXEBUQEvAQoB4wC6AI8AYwA3AAoA3v+x/4X/Wv8w/wj/4v6//p/+gf5n/lH+Pv4v/iT+Hf4b/h3+"
            + "I/4t/jz+T/5l/n/+nf69/uH+CP8w/1v/h/+0/+L/DwA9AGoAlgDBAOoAEQE1AVcBdQGQAagBuwHK"
            + "AdYB3QHgAd4B2QHPAcIBsAGbAYIBZgFHASUBAAHaALIAiABdADEABQDa/67/g/9Z/zD/Cf/l/sL+"
            + "o/6G/m3+WP5G/jf+Lf4n/iX+KP4u/jn+R/5a/nD+iv6n/sj+6/4R/zn/Y/+O/7r/5/8TAEAAbACX"
            + "AMEA6QAPATIBUwFwAYoBoQGzAcIBzQHTAdYB1AHOAcQBtwGlAZABdwFbAT0BGwH3ANEAqgCAAFYA"
            + "KwAAANb/q/+B/1j/MP8K/+f+xv6n/ov+c/5e/k3+QP42/jH+L/4y/jn+RP5S/mX+e/6V/rL+0v71"
            + "/hr/Qf9q/5X/wP/s/xcAQwBuAJkAwQDoAA0BLwFPAWsBhAGaAawBugHEAcoBzAHKAcQBugGsAZoB"
            + "hQFtAVEBMwESAe4AyQCiAHkAUAAmAP3/0v+o/3//V/8w/wz/6f7J/qv+kf55/mX+Vf5I/j/+Ov45"
            + "/jz+Q/5O/l3+cP6G/qD+vP7c/v7+I/9K/3L/nP/G//H/GwBGAHAAmgDBAOcACwEsAUsBZgF/AZMB"
            + "pAGyAbsBwQHCAcABuQGvAaEBkAF7AWIBRwEpAQgB5gDBAJoAcwBKACEA+P/P/6b/fv9X/zH/Df/r"
            + "/sz+r/6W/n/+bP5c/lD+SP5D/kP+Rv5O/ln+aP56/pH+qv7G/ub+CP8s/1L/ef+i/8z/9v8fAEkA"
            + "cgCaAMEA5gAJASkBRwFhAXkBjQGdAaoBswG4AbkBtgGvAaUBlwGFAXABWAE9ASAB/wDdALkAkwBs"
            + "AEQAHAD0/8z/o/98/1b/Mf8P/+7+z/60/pv+hf5y/mP+WP5Q/kz+TP5Q/lj+Y/5y/oX+m/60/tD+"
            + "7/4R/zT/Wv+A/6j/0f/7/yMATAB0AJsAwQDlAAcBJgFDAVwBcwGGAZYBogGqAa8BrwGsAaUBmwGN"
            + "AXsBZgFOATQBFgH3ANUAsQCMAGYAPwAXAPD/yP+h/3v/Vv8y/xD/8P7T/rj+oP6L/nn+a/5g/ln+"
            + "Vf5W/lr+Yv5t/nz+j/6l/r7+2v74/hn/PP9h/4f/r//X////JgBOAHYAnADBAOQABAEjAT8BVwFt"
            + "AYABjwGaAaIBpgGmAaMBnAGRAYMBcQFdAUUBKgENAe4AzQCqAIUAYAA5ABIA7P/G/5//ev9V/zP/"
            + "Ev/z/tb+vP6l/pH+gP5y/mj+Yf5e/l/+Y/5s/nf+hv6Z/q/+yP7j/gH/Iv9E/2j/jv+0/9z/AgAq"
            + "AFEAdwCcAMAA4gACASABOwFTAWgBeQGIAZIBmgGdAZ0BmQGSAYcBeQFoAVMBOwEhAQUB5gDFAKMA"
            + "fwBaADQADgDp/8P/nf95/1X/M/8T//X+2f7A/qr+lv6G/nn+b/5p/mf+aP5t/nX+gf6Q/qP+uP7R"
            + "/uz+Cv8q/0z/b/+U/7r/4f8GAC0AUwB5AJ0AwADhAAABHAE2AU4BYgFzAYEBiwGRAZUBlAGQAYkB"
            + "fgFvAV4BSgEyARgB/ADeAL0AmwB4AFQALwAKAOX/wP+c/3j/Vf80/xX/+P7d/sT+r/6c/oz+gP53"
            + "/nL+cP5x/nb+f/6K/pr+rP7C/tr+9f4S/zL/U/92/5r/wP/l/woAMABVAHoAnQC/AN8A/QAZATIB"
            + "SQFcAW0BegGDAYkBjAGLAYcBfwF0AWYBVQFAASkBEAH0ANYAtgCVAHIATgAqAAYA4v++/5r/d/9V"
            + "/zX/F//6/uD+yf60/qL+k/6H/n/+ev54/nr+f/6I/pT+o/62/sv+4/7+/hv/Ov9b/33/oP/F/+r/"
            + "DgAzAFcAewCdAL4A3gD7ABYBLgFEAVcBZgFzAXwBggGEAYMBfgF2AWsBXQFMATgBIQEHAewAzgCv"
            + "AI4AbABJACYAAgDf/7v/mP92/1X/Nv8Z//3+5P7N/rn+p/6Z/o7+hv6B/oD+gv6I/pH+nf6s/r/+"
            + "1P7s/gb/I/9B/2L/g/+m/8r/7v8RADYAWQB8AJ4AvgDcAPkAEwEqAT8BUQFgAWwBdQF6AXwBegF2"
            + "AW4BYgFUAUMBLwEYAf8A5ADHAKgAiABmAEQAIQD//9z/uf+X/3b/Vv83/xr/AP/n/tH+vv6t/p/+"
            + "lf6N/on+iP6L/pH+mv6m/rX+x/7d/vT+Dv8r/0n/aP+K/6z/z//y/xUAOABbAH0AngC9ANoA9gAP"
            + "ASYBOgFMAVoBZQFtAXIBdAFyAW0BZQFaAUsBOgEmARAB9wDcAL8AoQCBAGEAPwAdAPv/2f+3/5b/"
            + "df9W/zj/HP8C/+v+1f7C/rL+pf6b/pX+kf6Q/pP+mf6i/q/+vv7Q/uX+/P4W/zL/UP9v/5D/sf/U"
            + "//b/GAA7AFwAfgCeALwA2QD0AAwBIgE2AUYBVAFfAWYBawFsAWoBZQFcAVEBQwEyAR4BCAHvANUA"
            + "uACbAHsAWwA6ABkA+P/W/7X/lP91/1b/Of8e/wX/7v7Z/sf+uP6r/qL+nP6Y/pj+m/6i/qv+t/7H"
            + "/tn+7f4F/x7/Of9X/3X/lf+2/9j/+v8bAD0AXgB+AJ0AuwDXAPEACQEeATEBQQFOAVgBXwFjAWQB"
            + "YgFdAVQBSQE6ASkBFgEAAegAzQCyAJQAdQBWADUAFQD1/9T/s/+T/3T/V/87/yD/CP/x/t7+zP69"
            + "/rH+qf6j/qD+oP6j/qr+s/7A/s/+4f72/gz/Jv9B/13/fP+b/7v/3P/+/x4APwBfAH8AnQC6ANUA"
            + "7gAFARoBLAE8AUgBUgFZAVwBXQFaAVQBTAFAATIBIQEOAfgA4ADGAKsAjgBwAFEAMQARAPH/0f+x"
            + "/5L/dP9X/zz/Iv8L//X+4v7R/sP+t/6v/qr+p/6o/qv+sv67/sj+1/7p/v3+FP8t/0j/ZP+C/6H/"
            + "wP/h/wAAIQBBAGEAfwCdALkA0wDsAAIBFgEoATYBQgFMAVIBVQFVAVIBTQFEATgBKgEZAQYB8ADZ"
            + "AL8ApACIAGoATAAtAA0A7v/P/7D/kf90/1j/Pf8k/w3/+P7m/tb+yP69/rX+sP6u/q/+s/66/sP+"
            + "0P7f/vH+Bf8c/zT/Tv9q/4j/pv/F/+X/BAAjAEMAYgCAAJ0AuADRAOkA/wASASMBMQE9AUUBSwFO"
            + "AU4BSwFFATwBMAEiAREB/gDpANIAuQCeAIIAZQBHACgACQDr/83/rv+R/3T/Wf8//yb/EP/8/ur+"
            + "2v7N/sP+vP63/rX+tv67/sL+y/7Y/uf++f4N/yP/O/9V/3H/jf+r/8r/6f8HACYARQBjAIAAnAC3"
            + "ANAA5wD8AA4BHgEsATcBPwFFAUcBRwFDAT0BNAEpARsBCgH3AOIAywCyAJgAfABgAEIAJAAGAOn/"
            + "y/+t/5D/dP9Z/0D/Kf8T///+7v7f/tP+yf7C/r7+vP6+/sL+yf7T/uD+7/4A/xT/Kv9C/1v/dv+T"
            + "/7D/zv/s/woAKABGAGQAgACcALUAzgDkAPgACgEaAScBMQE5AT4BQAFAATwBNgEtASEBEwECAfAA"
            + "2wDEAKwAkgB3AFsAPgAgAAMA5v/J/6z/j/90/1r/Qv8r/xb/A//y/uT+2P7P/sj+xP7D/sX+yf7R"
            + "/tv+5/72/gj/G/8x/0n/Yv98/5j/tf/S//D/DQArAEgAZQCAAJsAtADMAOEA9QAGARUBIgEsATMB"
            + "OAE6ATkBNQEuASUBGgEMAfsA6QDUAL4ApgCMAHEAVgA5AB0AAADj/8f/qv+P/3T/W/9D/y3/Gf8G"
            + "//b+6P7d/tT+zv7L/sr+zP7Q/tj+4v7v/v7+D/8i/zj/T/9o/4L/nf+5/9b/8/8QAC0ASQBlAIAA"
            + "mgCzAMoA3wDyAAMBEQEdAScBLQEyATMBMgEuAScBHgETAQQB9ADiAM0AtwCgAIYAbABRADUAGQD+"
            + "/+H/xf+p/47/df9c/0X/L/8b/wr/+v7t/uL+2v7U/tH+0P7T/tj+3/7p/vb+Bf8W/yn/Pv9V/27/"
            + "h/+i/77/2v/3/xIALwBLAGYAgACaALEAyADcAO4A/wANARgBIQEoASsBLQErAScBIAEXAQsB/QDt"
            + "ANsAxwCxAJoAgQBnAE0AMQAWAPv/3//D/6j/jv91/13/Rv8x/x7/Df/+/vH+5/7f/tr+1/7X/tn+"
            + "3v7m/vD+/f4M/x3/MP9F/1v/c/+N/6f/wv/e//r/FQAxAEwAZwCAAJkAsADGANkA6wD7AAgBEwEc"
            + "ASIBJQEmASUBIAEZARABBAH3AOYA1ADBAKsAlAB8AGIASAAtABIA+P/d/8L/p/+O/3X/Xv9I/zT/"
            + "If8R/wL/9v7s/uX+4P7d/t3+4P7l/u3+9/4E/xP/I/82/0v/Yf95/5L/rP/G/+L//f8XADMATQBn"
            + "AIAAmACvAMQA1wDoAPcABAEOARcBHAEfASABHgEaARMBCQH+APAA4ADOALoApQCOAHcAXgBEACoA"
            + "DwD1/9v/wP+n/47/dv9f/0r/Nv8k/xT/Bv/6/vH+6v7l/uP+5P7m/uz+9P7+/gv/Gf8q/z3/Uf9n"
            + "/37/l/+w/8r/5f8AABoANABOAGgAgACXAK0AwQDUAOUA8wAAAQoBEQEXARkBGgEYARMBDAEDAfcA"
            + "6QDZAMgAtACfAIkAcgBZAEAAJgAMAPP/2f+//6b/jf92/2D/S/84/yf/F/8K///+9v7v/uv+6f7q"
            + "/u3+8v76/gX/Ef8g/zD/Q/9X/23/hP+c/7X/zv/o/wIAHAA2AE8AaACAAJYArAC/ANEA4QDvAPsA"
            + "BQEMAREBFAEUAREBDQEGAfwA8QDjANMAwgCuAJoAhABtAFUAPAAiAAkA8P/X/77/pf+N/3f/Yf9N"
            + "/zv/Kv8b/w7/A//7/vT+8P7v/vD+8/75/gH/C/8Y/yb/N/9J/13/cv+J/6D/uf/S/+z/BAAeADcA"
            + "UABoAIAAlgCqAL0AzwDeAOwA9wAAAQcBDAEOAQ4BCwEGAf8A9gDqAN0AzQC8AKkAlAB/AGgAUAA4"
            + "AB8ABgDu/9X/vP+l/43/d/9i/0//Pf8t/x7/Ev8H///++f72/vX+9v75/v/+B/8S/x7/LP89/0//"
            + "Yv93/47/pf+9/9b/7/8HACAAOQBRAGkAfwCVAKkAuwDMANsA6ADzAPwAAgEHAQgBCAEFAQAB+QDv"
            + "AOQA1gDHALYAowCPAHoAYwBMADQAHAADAOz/0/+7/6T/jf94/2T/Uf8//y//Iv8W/wz/BP/+/vv+"
            + "+v78/v/+Bf8N/xj/JP8y/0P/VP9o/33/kv+p/8H/2f/y/wkAIgA6AFIAaQB/AJQApwC5AMkA2ADk"
            + "AO8A9wD9AAEBAwECAf8A+gDzAOkA3gDQAMEAsACeAIoAdQBfAEgAMQAZAAEA6v/S/7r/pP+O/3n/"
            + "Zf9S/0H/Mv8l/xn/EP8J/wP/AP8A/wH/Bf8L/xT/Hv8q/zj/SP9a/23/gv+X/67/xf/c//X/DAAk"
            + "ADsAUgBpAH4AkgClALcAxwDVAOEA6wDzAPkA/AD+AP0A+gD0AO0A4wDYAMsAuwCrAJgAhQBwAFsA"
            + "RAAtABYA///o/9D/uf+j/47/ef9m/1T/RP81/yj/Hf8U/w3/CP8G/wX/B/8L/xH/Gf8k/zD/Pv9O"
            + "/1//cv+G/5z/sv/I/+D/9/8OACUAPABTAGkAfgCRAKQAtQDEANEA3QDnAO4A9AD3APgA9wD0AO4A"
            + "5wDeANIAxQC2AKUAkwCAAGwAVgBAACoAEwD9/+b/z/+5/6P/jv96/2f/Vv9G/zj/K/8h/xj/Ev8N"
            + "/wv/C/8N/xH/F/8f/yr/Nv9E/1T/Zf93/4v/oP+2/8z/4//6/xAAJwA+AFQAaQB9AJAAogCyAMEA"
            + "zgDZAOMA6gDvAPIA8wDyAO4A6QDhANgAzAC/ALAAoACOAHsAZwBSAD0AJwAQAPr/5P/O/7j/o/+O"
            + "/3v/af9Y/0j/O/8v/yX/HP8W/xL/EP8Q/xL/Fv8d/yX/L/88/0n/Wf9q/3z/kP+k/7r/0P/m//z/"
            + "EgApAD8AVABpAHwAjwCgALAAvwDLANYA3wDmAOoA7QDuAOwA6QDjANwA0gDHALoAqwCbAIkAdwBj"
            + "AE4AOQAjAA0A+P/i/8z/t/+i/4//fP9q/1r/S/8+/zL/KP8g/xr/F/8V/xX/F/8c/yL/K/81/0H/"
            + "T/9e/2//gf+U/6j/vf/T/+n///8UACoAPwBUAGkAfACOAJ8ArgC8AMgA0gDbAOEA5gDoAOkA5wDj"
            + "AN4A1gDNAMEAtACmAJYAhQByAF8ASwA2ACAACwD2/+H/y/+2/6L/j/99/2v/XP9N/0D/Nf8s/yT/"
            + "H/8b/xr/Gv8d/yH/KP8w/zr/Rv9U/2P/dP+G/5n/rP/B/9b/7P8AABYAKwBAAFUAaAB7AI0AnQCs"
            + "ALkAxQDPANcA3QDhAOQA5ADiAN4A2ADRAMcAvACvAKEAkQCAAG4AWwBHADIAHQAIAPT/3//K/7b/"
            + "ov+P/37/bf9d/1D/Q/84/y//KP8j/yD/Hv8f/yL/J/8t/zb/QP9M/1n/aP95/4r/nf+w/8T/2f/u"
            + "/wIAGAAtAEEAVQBoAHoAiwCbAKoAtwDCAMsA0wDZAN0A3wDfAN0A2QDTAMsAwgC3AKoAnACMAHsA"
            + "agBXAEMALwAbAAYA8v/d/8n/tf+i/5D/fv9u/1//Uv9G/zz/M/8s/yf/JP8j/yT/J/8s/zL/O/9F"
            + "/1H/Xv9t/33/j/+h/7T/yP/c//H/BQAZAC4AQgBVAGgAegCKAJoAqAC0AL8AyADPANUA2QDaANoA"
            + "2ADUAM4AxgC9ALIApQCXAIgAdwBlAFMAQAAsABgABADw/9z/yP+1/6L/kP9//3D/Yf9U/0n/P/83"
            + "/zD/K/8p/yj/Kf8s/zH/N/9A/0r/Vv9j/3L/gv+T/6X/uP/L/9//8/8HABsALwBCAFUAaAB5AIkA"
            + "mAClALEAvADFAMwA0QDUANYA1QDTAM8AyQDBALgArQCgAJIAgwBzAGEATwA8ACkAFQABAO//2//H"
            + "/7T/ov+R/4D/cf9j/1f/S/9C/zr/NP8w/y3/LP8u/zH/Nv88/0X/T/9b/2j/dv+G/5f/qf+7/87/"
            + "4v/2/wkAHAAwAEMAVgBnAHgAiACWAKMArwC5AMEAyADNANAA0QDRAM4AygDEALwAswCoAJsAjgB/"
            + "AG8AXgBMADkAJgATAAAA7f/a/8f/tP+i/5H/gv9z/2X/Wf9O/0X/Pf84/zT/Mf8x/zL/Nv87/0H/"
            + "Sv9U/2D/bf97/4r/m/+s/7//0f/l//j/CgAeADEARABWAGcAdwCGAJQAoQCsALYAvgDEAMkAzADN"
            + "AMwAygDFAL8AtwCuAKMAlwCJAHoAawBaAEgANgAjABAA/v/r/9j/xv+0/6P/kv+D/3T/Z/9b/1H/"
            + "SP9B/zv/OP82/zX/N/86/z//Rv9P/1n/ZP9x/3//j/+f/7D/wv/U/+f/+v8MAB8AMgBEAFYAZgB2"
            + "AIUAkwCfAKoAswC7AMEAxQDIAMkAyADFAMEAugCzAKkAnwCSAIUAdgBnAFYARQAzACEADgD8/+r/"
            + "1//F/7T/o/+T/4T/dv9p/17/VP9L/0T/P/88/zr/Ov87/z//RP9L/1P/Xf9p/3b/hP+T/6P/tP/F"
            + "/9f/6v/8/w4AIAAzAEQAVgBmAHUAhACRAJ0ApwCwALgAvQDBAMQAxADDAMAAvAC2AK4ApQCaAI4A"
            + "gQByAGMAUwBCADAAHgAMAPv/6P/W/8X/s/+j/5P/hf93/2v/YP9W/07/SP9D/z//Pv8+/0D/Q/9J"
            + "/1D/WP9i/23/ev+I/5f/pv+3/8j/2v/s//7/EAAiADMARQBVAGUAdACCAI8AmwClAK0AtAC6AL4A"
            + "wADAAL8AvAC3ALEAqQCgAJYAigB8AG4AXwBPAD4ALQAcAAoA+f/n/9X/xP+z/6P/lP+G/3n/bf9i"
            + "/1n/Uf9L/0b/Q/9C/0L/RP9I/03/VP9d/2b/cv9+/4z/mv+q/7r/y//d/+7/AAARACMANABFAFUA"
            + "ZQBzAIEAjQCYAKIAqgCxALYAugC8ALwAuwC4ALMArQClAJwAkQCFAHgAagBbAEwAOwAqABkACAD3"
            + "/+b/1P/E/7P/pP+V/4f/ev9v/2T/XP9U/07/Sv9H/0b/Rv9I/0z/Uv9Z/2H/a/92/4L/kP+e/63/"
            + "vv/O/9//8f8BABMAJAA1AEUAVQBkAHIAfwCLAJYAoACoAK4AswC2ALgAuAC3ALMArwCoAKEAmACN"
            + "AIEAdQBnAFgASAA4ACgAFwAGAPX/5P/U/8P/s/+k/5b/iP98/3H/Z/9e/1f/Uf9N/0v/Sv9K/03/"
            + "Uf9W/13/Zf9v/3r/hv+U/6L/sf/B/9H/4v/z/wMAFAAlADUARQBVAGQAcQB+AIoAlACdAKUAqwCw"
            + "ALMAtAC0ALIArwCqAKQAnACTAIkAfQBxAGMAVQBFADUAJQAUAAQA9P/j/9P/w/+z/6T/lv+J/33/"
            + "c/9p/2H/Wv9U/1H/Tv9O/07/Uf9V/1r/Yf9p/3P/fv+K/5f/pf+0/8T/1P/k//X/BQAVACYANgBG"
            + "AFUAYwBwAH0AiACSAJsAogCoAKwArwCwALAArgCrAKYAoACYAI8AhQB5AG0AXwBRAEIAMwAjABIA"
            + "AgDy/+L/0v/C/7P/pf+X/4v/f/90/2v/Y/9d/1j/VP9S/1H/Uv9V/1n/Xv9l/27/d/+C/47/m/+p"
            + "/7f/x//W/+b/9/8GABcAJwA2AEYAVABiAG8AewCGAJAAmACfAKUAqQCsAK0ArACqAKcAogCcAJQA"
            + "iwCBAHYAaQBcAE4APwAwACAAEAAAAPH/4f/R/8L/s/+l/5j/jP+B/3b/bf9m/2D/W/9X/1X/Vf9W"
            + "/1n/Xf9i/2n/cv97/4b/kv+e/6z/uv/J/9n/6f/5/wgAGAAoADcARgBUAGIAbgB6AIQAjgCWAJ0A"
            + "ogCmAKgAqQCpAKcAowCeAJgAkACHAH0AcgBmAFkASwA8AC0AHgAOAP//8P/g/9H/wv+0/6b/mf+N"
            + "/4L/eP9w/2j/Yv9e/1v/Wf9Z/1r/Xf9h/2b/bf92/3//iv+V/6L/r/+9/8z/2//r//v/CQAZACgA"
            + "NwBGAFQAYQBtAHgAgwCMAJMAmgCfAKMApQCmAKUAowCfAJoAlACMAIMAeQBuAGIAVQBIADoAKwAc"
            + "AAwA/v/u/9//0P/C/7T/pv+a/47/hP96/3L/a/9l/2H/Xv9c/1z/Xv9g/2X/av9x/3n/g/+N/5n/"
            + "pf+y/8D/z//e/+3//P8LABoAKQA4AEYAUwBgAGwAdwCBAIoAkQCXAJwAnwCiAKIAoQCfAJsAlgCQ"
            + "AIgAgAB2AGsAXwBSAEUANwAoABkACgD8/+3/3v/Q/8H/tP+n/5v/kP+F/3z/dP9t/2j/ZP9h/2D/"
            + "YP9h/2T/aP9u/3X/ff+G/5H/nP+o/7X/w//R/+D/7//+/wwAGwAqADgARgBTAF8AawB2AH8AhwCP"
            + "AJUAmQCcAJ4AnwCeAJsAmACTAIwAhQB8AHIAZwBcAE8AQgA0ACYAFwAJAPv/7P/d/8//wf+0/6j/"
            + "nP+R/4f/fv92/3D/a/9n/2T/Y/9j/2X/aP9s/3L/ef+B/4r/lP+g/6z/uP/G/9T/4v/x/wAADQAc"
            + "ACoAOABGAFMAXwBqAHQAfQCFAIwAkgCWAJkAmwCbAJoAmACUAI8AiQCBAHgAbwBkAFgATAA/ADIA"
            + "JAAVAAcA+f/r/93/z//B/7T/qP+d/5L/iP+A/3j/cv9t/2r/Z/9m/2f/aP9r/3D/dv98/4T/jv+Y"
            + "/6P/r/+7/8n/1v/k//P/AAAPAB0AKwA4AEYAUgBeAGkAcwB8AIMAigCPAJQAlgCYAJgAlwCUAJAA"
            + "iwCFAH4AdQBrAGEAVQBJADwALwAhABMABQD4/+r/3P/O/8H/tf+p/57/k/+K/4L/e/91/3D/bP9q"
            + "/2r/av9s/2//c/95/4D/iP+R/5v/pv+y/77/y//Z/+b/9P8CABAAHgArADkARQBSAF0AaABxAHoA"
            + "gQCIAI0AkQCTAJUAlQCTAJEAjQCIAIEAegByAGgAXgBSAEYAOgAtAB8AEgAEAPf/6f/b/87/wf+1"
            + "/6n/n/+V/4z/hP99/3f/c/9v/23/bf9t/2//cv93/33/g/+L/5T/nv+p/7X/wf/O/9v/6P/2/wMA"
            + "EQAeACwAOQBFAFEAXABmAHAAeAB/AIUAigCOAJAAkgCSAJAAjQCJAIQAfgB3AG4AZQBaAE8ARAA3"
            + "ACoAHQAQAAIA9f/o/9v/zv/B/7X/qv+g/5b/jf+F/3//ef91/3L/cP9w/3H/c/92/3r/gP+H/4//"
            + "mP+h/6z/t//E/9D/3f/q//j/BAASAB8ALAA5AEUAUQBbAGUAbgB2AH0AgwCIAIsAjgCPAI4AjQCK"
            + "AIYAgQB7AHMAawBiAFcATQBBADUAKAAbAA4AAQD0/+f/2v/N/8H/tv+r/6H/l/+P/4f/gf98/3j/"
            + "df9z/3P/dP92/3n/fv+D/4r/kv+b/6X/r/+6/8b/0v/f/+z/+f8GABMAIAAtADkARQBQAFoAZABt"
            + "AHUAewCBAIUAiQCLAIwAiwCKAIcAgwB+AHcAcABoAF8AVQBKAD4AMgAmABkADAAAAPP/5v/a/83/"
            + "wf+2/6v/ov+Y/5D/if+D/37/ev94/3b/dv93/3n/fP+B/4f/jf+V/57/qP+y/73/yf/V/+H/7v/7"
            + "/wcAFAAhAC0AOQBEAE8AWgBjAGsAcwB5AH8AgwCGAIgAiQCIAIcAhACAAHoAdABtAGUAXABSAEcA"
            + "PAAwACQAFwALAP//8v/m/9n/zf/C/7f/rP+j/5r/kv+L/4X/gP99/3r/ef95/3r/fP+A/4T/iv+R"
            + "/5j/of+q/7X/wP/L/9f/4//w//z/CAAVACEALQA5AEQATwBZAGIAagBxAHcAfQCBAIQAhQCGAIUA"
            + "gwCAAHwAdwBxAGoAYgBZAE8ARAA5AC4AIgAWAAkA/v/x/+X/2f/N/8L/t/+t/6T/m/+T/43/h/+D"
            + "/3//ff98/3z/ff9//4P/h/+N/5T/m/+k/63/t//C/83/2f/l//H//v8JABYAIgAuADkARABOAFgA"
            + "YQBoAG8AdQB6AH4AgQCDAIMAggCAAH0AeQB0AG4AZwBfAFYATABCADcALAAgABQACAD8//D/5P/Y"
            + "/83/wv+3/67/pf+c/5X/j/+J/4X/gv9//37/f/+A/4L/hv+K/5D/l/+e/6f/sP+6/8X/0P/b/+f/"
            + "8////woAFgAiAC4AOQBEAE4AVwBfAGcAbgB0AHgAfAB+AIAAgAB/AH0AegB2AHEAawBkAFwAUwBJ"
            + "AD8ANQApAB4AEgAGAPv/7//j/9j/zf/C/7j/rv+m/57/l/+Q/4v/h/+E/4L/gf+B/4P/hf+J/43/"
            + "k/+a/6H/qv+z/73/x//S/93/6f/1/wAACwAXACMALgA5AEMATQBWAF4AZgBsAHIAdgB6AHwAfQB9"
            + "AH0AewB3AHMAbgBoAGEAWQBQAEcAPQAyACcAHAARAAUA+v/u/+P/2P/N/8L/uP+v/6f/n/+Y/5L/"
            + "jf+J/4b/hf+E/4T/hv+I/4z/kP+W/53/pP+s/7X/v//J/9T/3//q//b/AQAMABgAIwAuADkAQwBM"
            + "AFUAXQBkAGoAcAB0AHcAegB7AHsAegB4AHUAcABrAGUAXgBWAE4ARAA7ADAAJQAaAA8AAwD5/+7/"
            + "4v/X/83/w/+5/7D/qP+g/5r/lP+P/4v/if+H/4b/h/+I/4v/j/+T/5n/n/+n/6//uP/B/8v/1v/h"
            + "/+z/9/8CAA0AGQAkAC4AOQBCAEwAVABcAGMAaQBuAHIAdQB3AHgAeAB3AHUAcgBtAGgAYgBbAFQA"
            + "SwBCADgALgAjABkADQACAPj/7f/i/9f/zf/D/7n/sf+p/6L/m/+W/5H/jv+L/4n/if+K/4v/jv+S"
            + "/5b/nP+i/6r/sv+6/8T/zv/Y/+P/7v/5/wMADgAZACQALgA4AEIASwBTAFsAYQBnAGwAcABzAHUA"
            + "dgB2AHQAcgBvAGsAZgBgAFkAUQBJAEAANgAsACIAFwAMAAEA9//s/+H/1//N/8P/uv+y/6r/o/+d"
            + "/5f/k/+Q/43/jP+L/4z/jv+R/5T/mf+f/6X/rP+0/73/xv/Q/9r/5P/v//r/BAAPABoAJAAuADgA"
            + "QQBKAFIAWQBgAGUAagBuAHEAcgBzAHMAcgBvAGwAaABjAF0AVgBOAEYAPQA0ACoAIAAVAAsAAAD2"
            + "/+v/4f/X/83/w/+7/7L/q/+k/57/mf+V/5L/j/+O/47/j/+R/5P/l/+c/6H/qP+v/7f/v//I/9L/"
            + "3P/m//H/+/8FABAAGgAlAC8AOABBAEkAUQBYAF4AZABoAGwAbwBwAHEAcABvAG0AaQBlAGAAWgBT"
            + "AEwARAA7ADIAKAAeABQACQAAAPX/6//g/9b/zf/E/7v/s/+s/6X/oP+b/5f/lP+S/5H/kP+R/5P/"
            + "lv+a/57/pP+q/7H/uf/B/8r/1P/e/+j/8v/9/wYAEQAbACUALwA4AEEASQBQAFcAXQBiAGcAagBs"
            + "AG4AbgBuAG0AagBnAGMAXgBYAFEASgBBADkAMAAmABwAEgAIAP//9P/q/+D/1v/N/8T/vP+0/63/"
            + "p/+h/5z/mf+W/5T/k/+T/5T/lv+Z/5z/of+m/63/tP+7/8T/zf/W/9//6f/0//7/BwARABsAJQAv"
            + "ADgAQABIAE8AVgBcAGEAZQBoAGoAbABsAGwAagBoAGQAYABbAFUATgBHAD8ANwAuACQAGwARAAcA"
            + "/v/z/+n/4P/W/83/xf+8/7X/rv+o/6P/nv+a/5j/lv+V/5X/lv+Y/5v/n/+j/6n/r/+2/77/xv/P"
            + "/9j/4f/r//X///8IABIAHAAlAC4ANwBAAEcATgBVAFoAXwBjAGYAaABqAGoAaQBoAGUAYgBeAFkA"
            + "UwBMAEUAPQA1ACwAIwAZAA8ABQD9//P/6f/f/9b/zf/F/73/tv+v/6n/pP+g/5z/mv+Y/5f/l/+Z"
            + "/5v/nv+i/6b/rP+y/7n/wf/J/9H/2v/j/+3/9v8AAAkAEgAcACUALQA2AD0ARQBLAFEAVgBbAF4A"
            + "YQBjAGQAZABjAGEAXwBbAFcAUgBNAEYAPwA4ADAAKAAfABYADQAEAPz/8//q/+H/2f/R/8n/wv+7"
            + "/7b/sP+s/6j/pf+j/6L/of+i/6P/pf+o/6v/sP+1/7r/wf/H/8//1//f/+f/8P/4/wAACQARABoA"
            + "IgAqADEAOAA/AEQASgBOAFIAVQBXAFkAWgBaAFkAVwBVAFIATgBKAEQAPwA4ADIAKwAjABsAEwAL"
            + "AAMA+//z/+v/4//c/9X/zv/I/8L/vf+4/7T/sf+u/6z/q/+r/6v/rP+u/7H/tP+4/73/wv/I/87/"
            + "1f/c/+P/6v/y//r/AQAJABAAGAAfACYALQAzADkAPgBCAEYASgBMAE4AUABQAFAATwBOAEwASQBF"
            + "AEEAPQA3ADIALAAlAB4AFwAQAAkAAgD7//T/7f/m/9//2f/T/83/yP/D/7//vP+5/7f/tf+0/7T/"
            + "tf+2/7j/uv+9/8H/xf/J/8//1P/a/+D/5//u//T/+/8BAAgADwAWABwAIgAoAC4AMwA3ADsAPwBC"
            + "AEQARgBHAEcARwBGAEUAQwBAAD0AOQA1ADEALAAmACAAGgAUAA4ABwABAPv/9f/u/+j/4v/d/9f/"
            + "0//O/8r/x//E/8H/v/++/73/vf++/7//wP/C/8X/yP/M/9D/1f/a/9//5f/r//D/9//9/wIACAAO"
            + "ABQAGQAfACQAKQAtADEANAA3ADoAPAA9AD4APwA+AD4APAA6ADgANQAyAC4AKgAmACEAHAAWABEA"
            + "CwAGAAAA+//2//D/6//m/+H/3P/Y/9T/0f/O/8v/yf/H/8b/xv/G/8b/x//J/8v/zf/Q/9P/1//b"
            + "/9//5P/p/+7/8//4//7/AgAHAA0AEgAWABsAHwAkACcAKwAuADAAMgA0ADUANgA2ADYANQA0ADIA"
            + "MAAuACsAKAAkACAAHAAXABMADgAJAAQAAAD7//f/8v/t/+n/5f/h/93/2v/X/9T/0v/R/8//zv/O"
            + "/87/zv/P/9H/0v/V/9f/2v/d/+H/5f/p/+3/8f/1//r///8CAAcACwAPABQAGAAbAB8AIgAlACcA"
            + "KQArACwALQAuAC4ALgAtACwAKwApACcAJAAhAB4AGwAXABMADwALAAcAAwAAAPz/+P/0//D/7P/p"
            + "/+X/4v/g/93/2//Z/9j/1//W/9b/1v/W/9f/2P/a/9z/3v/g/+P/5v/p/+3/8P/0//j/+////wIA"
            + "BgAKAA0AEQAUABcAGgAcAB8AIQAjACQAJQAmACYAJgAmACUAJAAjACIAIAAeABsAGQAWABMAEAAM"
            + "AAkABgACAAAA/P/5//b/8v/v/+3/6v/n/+X/4//i/+D/3//e/97/3f/e/97/3//g/+H/4//k/+b/"
            + "6f/r/+7/8f/0//f/+v/9/wAAAgAFAAgACwAOABAAEwAVABcAGQAbABwAHQAeAB4AHwAfAB8AHgAd"
            + "ABwAGwAZABgAFgATABEADwAMAAoABwAEAAEAAAD9//r/+P/1//P/8P/u/+z/6//p/+j/5//m/+X/"
            + "5f/l/+X/5f/m/+f/6P/p/+v/7P/u//D/8v/0//f/+f/7//7/AAACAAQABgAJAAsADQAPABAAEgAT"
            + "ABUAFgAWABcAFwAYABgAFwAXABYAFQAUABMAEgAQAA8ADQALAAkABwAFAAMAAQAAAP3/+//5//j/"
            + "9v/0//P/8f/w/+//7v/t/+3/7P/s/+z/7P/s/+3/7f/u/+//8P/y//P/9f/2//j/+f/7//3///8A"
            + "AAEAAwAFAAYACAAJAAsADAANAA4ADwAPABAAEAARABEAEQAQABAAEAAPAA4ADQAMAAsACgAJAAcA"
            + "BgAFAAMAAgAAAAAA/v/9//z/+v/5//j/9//2//X/9P/0//P/8//z//P/8//z//P/8//0//T/9f/2"
            + "//f/+P/5//r/+//8//3//v///wAAAQACAAMABAAFAAYABwAHAAgACQAJAAoACgAKAAoACgAKAAoA"
            + "CgAJAAkACAAIAAcABgAGAAUABAADAAIAAgABAAAAAAD///7//v/9//z//P/7//v/+v/6//r/+f/5"
            + "//n/+f/5//n/+f/6//r/+v/7//v//P/8//3//f/+//7///8AAAAAAAAAAAEAAQACAAIAAgADAAMA"
            + "AwADAAQABAAEAAQABAAEAAQABAADAAMAAwADAAIAAgACAAIAAQABAAEAAAAAAAAAAAAAAAAAAAAA"
            + "AAAA//////////////////////////////////8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
                if let data = Data(base64Encoded: b64) {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("wcar-tap-open.wav")
                    try? data.write(to: url)
                    AudioServicesCreateSystemSoundID(url as CFURL, &openSoundID)
                }
            }
            if openSoundID != 0 { AudioServicesPlaySystemSound(openSoundID) }
        } else {
            if closeSoundID == 0 {
            let b64 = ""
            + "UklGRhCDAABXQVZFZm10IBAAAAABAAEARKwAAIhYAQACABAAZGF0YeyCAAAAAAcAHQBAAHEArADx"
            + "AD4BjwHkATkCjALcAiYDaAOiA9ID+AMTBCQEKwQpBB4EDQT3A9wDvwOhA4IDZQNJAzADGQMFA/IC"
            + "4QLQAr8CrQKXAn4CXwI6Ag4C2gGfAVwBEQG/AGcACgCq/0f/4v59/hr+uf1b/QD9qfxW/AT8tPtj"
            + "+xH7uvpc+vX5g/kE+XX41vcl92L2jvWq9LnzvfK78bfwt+/B7tztD+1g7NjrfetV62frtutH7Bvt"
            + "Ne6U7zbxF/Mz9YT3Afqj/F//KgL7BMcHggoiDZwP6BH+E9YVbBe7GMIZfxr1GiYbFRvIGkYalRm9"
            + "GMcXuhaeFXwUWhM9EiwRKhA7D18Olw3jDCoMggvqClsK1AlOCccIOgilBwUHWAaeBdcEAgQiAzgC"
            + "SAFTAF//a/59/Zf8u/vs+in6dPnN+DH4n/cV9472CPZ/9e30UPSk8+XyEPIl8SPwCe/a7ZjsSOvw"
            + "6ZXoQOf45cfktuPO4hnioOFq4X/h5OGe4rDjGuXb5vHoVusF7vTwG/Rt99/6ZP7uAXAF3ggpDEYP"
            + "KxLNFCUXLRngGjwcQR3uHUkeVB4WHpcd3hz0G+MasxluGB0XxxV1FCsT8BHHELIPtQ7NDfwMPwyU"
            + "C/cKZQrZCVEJyQg8CKgHCgdhBqwF6gQcBEIDYAJ2AYgAmf+r/sH93fwD/DT7cvq7+RL5c/je91H3"
            + "yPZA9rX1JPWJ9ODzJvNZ8nfxf/By71HuHu3e65TqSekB6MbmoOWX5LTjAeOF4kniVOKq4lLjTOSc"
            + "5T/nNOl36wHuy/DM8/r2SPqs/RYBfQTSBwoLGA7yEI8T5xXyF64ZFhsqHOscWx1+HVkd8xxUHIMb"
            + "iRpwGT8YABe6FXQUNRMBEt0QzA/PDucNFA1UDKULBAtuCuAJVgnMCD8IqwcQB2oGuQX8BDQEYQOF"
            + "AqIBugDR/+f+Af4h/Un8e/u4+gH6Vvm1+B74jvcC93j27fVc9cP0HfRo86HyyPHa8NjvxO6f7W3s"
            + "Muv16bvojOdw5m/lkeTg42PjIeMi42zjAuTn5B7mped86Z3rBe6r8Ijzkva++QD9TACYA9UG+Qn4"
            + "DMcPXRKyFMEWgxj2GRkb6xtvHKgcmhxNHMYbDRsqGicZChjdFqYVbhQ5Ew0S7xDiD+YO/g0qDWgM"
            + "tgsSC3kK6AlbCdAIQgiwBxYHcwbGBQ4FSwR+A6gCywHpAAUAIf9A/mP9jfzA+/76RvqZ+fb4XfjL"
            + "9z33svYl9pX1/fRa9Knz6fIX8jLxO/Az7xvu9+zK65rqbelK6DfnPuZm5bfkOeTz4+vjKeSu5IDl"
            + "oOYN6MbpyOsP7pPwTfM19j/5YvyR/8AC5gX2COQLpw42EYkTmBVgF90YDBruGoUb0hvbG6QbNRuT"
            + "GscZ2BjPF7QWjRViFDgTFRL9EPQP+w4UDj4NegzGCx8LhArwCWEJ1QhHCLUHHQd8BtMFHwVhBJoD"
            + "ygLzARYBNwBZ/3v+ov3P/AP8QfuJ+tz5N/mc+Aj4ePfs9l72zvU39Zf06vMw82XyifGc8J/vk+57"
            + "7VvsOOsY6v/o9+cF5zPmhuUH5b3kr+Th5FjlF+Yh53XoE+r46x/ugvAb8+H1y/jP++H+9gEEBf8H"
            + "3QqUDRsQaRJ5FEUWyhcFGfUZnRr+Ghsb+hqhGhUaXxmFGI8XhRZuFVAUMhMYEgcRAhAMDyYOUQ2M"
            + "DNYLLQuPCvkJaAnaCEwIugckB4YG3wUvBXYEtAPqAhgCQgFoAI7/tf7f/Q79RfyE+8z6Hfp4+dv4"
            + "Rfi09yb3mPYI9nL11PQr9HXzsfLd8frwB/AG7/vt5+zQ67vqrumv6MXn9+ZO5s/lguVs5ZTl/uWs"
            + "5qLn3+hj6ivsNO548PHymPVi+Ej7Pf44AS8EFgfjCY0MCw9UEWMTMhW+FgMYABm4GSoaWxpPGgoa"
            + "lBnyGC0YShdRFkkVORQmExYSDBENEBoPNg5iDZwM5As6C5kKAgpwCeAIUQjABysHjwbrBT8FiwTN"
            + "AwgDPAJrAZYAwf/s/hr+TP2E/MT7DPte+rf5GfmC+PD3YPfS9kL2rfUR9Wz0u/P98jDyVfFs8Hbv"
            + "du5u7WPsWetW6mDpfei15w7nkOZA5iTmQ+ag5j/nIehI6bTqYexO7nTwz/JX9QP4y/ql/YYAZQM4"
            + "BvUIkQsFDkkQVxInFLgVBhcQGNUYWBmbGaIZchkQGYMY0BcAFxgWIBUdFBYTDxINERQQJQ9EDnAN"
            + "qgzyC0YLpAoLCncJ5whYCMcHMgeYBvcFTwWeBOUDJQNeApIBwwDy/yH/Uv6H/cL8A/xM+5369vlX"
            + "+b/4K/ib9wz3fPbo9U71rPQA9EfzgfKu8c7w4u/t7vDt7+zw6/fqCuou6WzoyOdK5/fm1+bt5j/n"
            + "z+ef6LLpB+ub7GzudvC08h71rfdY+hf94P+oAmcFEgihCgsNSA9TESUTuhQPFiMX9heIGNwY9RjY"
            + "GIoYEBhwF7IW2xXyFP0TARMFEgsRFxAtD08OfQ23DP8LUguvChQKfwnuCF4IzQc6B6IGAwZeBbEE"
            + "/QNBA38CuAHtACAAVP+J/sH9/fxA/Ir72/o0+pX5+/hn+Nb3R/e39iT2jPXs9ET0kPPR8gXyLvFL"
            + "8F/vbe537YLskuut6tnpG+l76P3nqeeE55Pn2udc6B3pHOpb69fsj+5+8J/y7fRg9/D5lPxE//UB"
            + "oAQ6B7sJGwxRDlgQKhLCEx4VOxYaF7oXHhhIGD0YAhiaFw0XYBaZFb8U2BPoEvYRBBEXEDIPVw6H"
            + "DcMMCgxcC7gKHQqHCfUIZQjUB0IHqwYPBm0FwwQTBFsDngLcARYBTQCF/73++P03/Xz8x/sZ+3L6"
            + "0fk3+aL4EfiB9/H2X/bJ9Sz1h/TY8x/zWvKL8bHwzu/l7vntDu0n7ErrferF6Sfpq+hW6CzoNOhx"
            + "6OfomOmF6rDrFe207orwkPLD9Br3kPkb/LL+TQHkA24G4Ag1C2MNZg83EdESMhRYFUEW7hZhF5wX"
            + "ohd4FyIXphYKFlQViRSvE8sS4hH5EBQQNA9dDo8NzAwUDGYLwgolCo4J/AhsCNsHSge0BhoGewXV"
            + "BCgEdQO8Av4BPAF4ALT/8P4u/nD9tvwC/FX7rvoN+nP53fhL+Lv3LPeb9gb2a/XK9B/0bPOt8uXx"
            + "E/E68Frvd+6V7bbs4esb62jqzulT6fzo0OjR6AXpcOkS6u/qBexW7d7umvCH8qD03fY4+ar7K/6w"
            + "ADMDqwUQCFkKfwx9DksQ5xFNE3kUbBUlFqYW7xYGF+wWqBY9FrEVCxVOFIETqhLLEesQDRAzD18O"
            + "lQ3UDB0MbwvKCi0KlgkDCXMI4wdSB74GJgaJBeYEPQSNA9kCHwJiAaIA4v8h/2L+pv3u/Dz8j/vp"
            + "+kj6rvkY+Yb49vdm99b2Qvaq9Qz1ZvS38//yPfJz8aLwy+/w7hfuQe1z7LPrBetu6vXpnulu6Wrp"
            + "lun16YrqV+tb7JjtCu+v8IPyg/Sn9un4Q/us/RwAjALzBEkHhgmkC5wNaA8EEW0SoBObFF8V7BVE"
            + "FmkWYBYsFtEVVRW+FBAUUBOEErER2RACEC4PYA6ZDdoMJAx3C9IKNQqdCQoJegjqB1oHxwYxBpYF"
            + "9gRQBKUD9AI/AoYBygAMAFD/lP7b/SX9dPzJ+yP7g/ro+VL5wPgw+KH3Efd/9un1TfWr9AH0TvOT"
            + "8tDxB/E48GbvlO7G7QDtReyc6wnrkuo66gfq/ukj6njqAeu/67Ls2+0478fwhPJr9Hf2ovjk+jf9"
            + "kv/uAUQEiwa9CNIKwwyMDigQlBHMEs8TnBQ1FZoVzRXTFa4VYxX3FG4UzhMcE1sSkhHEEPQPJw9d"
            + "DpoN3gwqDH4L2Qo8CqQJEQmBCPEHYgfQBjwGowUGBWMEvAMPA10CqAHwADYAfv/F/g7+W/2r/AH8"
            + "XPu8+iL6jPn5+Gn42/dM97v2J/aO9e/0SvSc8+fyK/Jo8aHw1+8N70buh+3T7C/sn+sp69HqnOqP"
            + "6qzq+Op16yXsCe0f7mnv4vCJ8ln0TvZh+I36yvwR/1oBnwPXBf0HCArzC7gNUw/AEP0RBhPcE4AU"
            + "8RQyFUUVLxXzFJYUHBSJE+MSLxJwEasQ5A8cD1gOmQ3gDC0MgwvfCkIKqwkXCYcI+AdqB9kGRwaw"
            + "BRUFdgTRAygDegLJARUBXwCp//T+QP6O/eH8OPyU+/X6WvrE+TL5o/gU+Ib39/Zl9s71M/WR9Onz"
            + "OfOD8sfxB/FE8ILvwu4J7lvtvOwv7LvrZOst6xvrM+t26+jri+xf7WXum+8B8ZLyTfQr9if4Pfpk"
            + "/Jj+zgACAywFRQdHCSsL7AyFDvMPMhFCEiATzRNJFJcUuBSwFIIUMxTHE0ITqBL/EUsRjxDQDw8P"
            + "UA6VDd8MMAyHC+QKSAqxCR4Jjgj/B3EH4gZRBr0FJAWIBOYDQAOWAukBOAGGANT/If9w/sH9Ff1u"
            + "/Mv7LPuS+v35a/nb+E74wPcy96L2DvZ19df0NPSJ89nyJPJq8a/w8+8674fu3+1E7bvsSezx67nr"
            + "pOu16/HrWezv7LXtq+7Q7yLxn/JE9A329Pf0+Qf8Jv5KAG4CigSXBo4IagomDL0NKw9uEIIRZxId"
            + "E6MT/RMqFDAUEBTOE28T9xJqEs0RIxFwELkP/w5GDo8N3QwwDIkL6ApMCrYJIwmUCAYIeQfrBlsG"
            + "yQUzBZkE+gNYA7ECBwJaAasA/f9N/57+8v1I/aL8APxj+8r6NPqj+RT5h/j692333vZN9rf1HfV9"
            + "9NjzLfN98srxFfFg8K7vAe9e7sftQu3R7HrsQewo7DXsaezI7FPtC+7y7gbwRvGv8kD09PXG97L5"
            + "sfu9/dD/4wHwA/AF3QeyCWgL/AxqDq4PxhCyEW8SABNkE50TrxOcE2gTFhOqEioSlxH4EE4Qnw/s"
            + "DjkOhw3ZDC8MigvrClAKugkpCZoIDQiAB/QGZQbVBUEFqQQOBG4DywIkAnsBzwAjAHf/y/4h/nr9"
            + "1fw1/Jj7APtr+tr5S/m/+DP4p/ca94v2+PVh9cX0JPR/89XyKPJ58crwHvB379juRu7E7Vbt/+zE"
            + "7Knsseze7DTtte1h7jnvPfBr8cPyQPTg9Z73dvlh+1v9XP9fAV0DUQU0BwEJsQpCDK4N9A4QEAAR"
            + "xRFeEswSERMvEygTABO7ElwS5hFfEcoQKhCCD9cOKg59DdMMLAyKC+wKUwq+CS0JnwgTCIcH/AZv"
            + "BuAFTgW5BCEEhAPkAkACmgHyAEkAoP/3/k/+qv0H/Wj8zfs1+6H6EPqD+ff4bPjh91b3yPY49qT1"
            + "DPVv9M/zKvOC8tnxMPGK8OjvT+/B7kLu1u2A7UTtJu0q7VHtn+0V7rXugO918JPx2fJE9ND1e/dA"
            + "+Rj7AP3w/uMA0wK6BJMGVwgBCo4L+Qw/Dl0PUhAeEb8RNhKFEq4SsxKYEl4SCxKhESURmRACEGMP"
            + "vw4YDnENywwnDIgL7ApVCsEJMQmkCBgIjgcEB3gG6wVbBckEMwSZA/wCXAK5ARQBbQDI/yH/fP7Z"
            + "/Tj9mvwA/Gn71vpG+rn5Lvmk+Br4kPcF93f25vVR9bn0HPR989vyN/KU8fLwVvDC7zjvvO5S7vzt"
            + "wO2g7Z/twe0H7nTuCe/H767wvPHx8kv0xfVd9w/51fqr/Iv+bgBQAisE+AW0B1gJ4ApJDI8Nrw6o"
            + "D3kQIhGiEfsRLhI+Ei4SABK4EVoR6BBmENgPQg+lDgQOYg3BDCEMhAvrClUKwwk0CagIHgiUBwsH"
            + "gQb2BWgF1wREBK0DEwN2AtYBNAGRAO7/Sv+n/gb+Z/3L/DL8nfsK+3v67/lk+dv4U/jK90H3tfYn"
            + "9pX1AfVp9M7zMPOS8vTxWPHB8DDwqu8y78nude447hbuEu4u7m7u0u5c7w7w5/Dn8QzzVPS+9UT3"
            + "5PiY+l38LP4AANQBogNlBRgHtQg5Cp8L5AwGDgIP2A+HEA8RcRGuEckRxBGhEWQREBGpEDEQrA8e"
            + "D4gO7g1RDbUMGQx/C+gKVQrECTcJrAgiCJoHEgeKBgAGdAXmBFUEwAMpA48C8gFTAbMAEgBy/9H+"
            + "Mv6V/fv8ZPzP+z77sPok+pr5EvmL+AT4fPfy9mf22PVH9bP0HPSE8+ryUfK68SjxnPAZ8KTvPu/q"
            + "7q3uie6C7pnu0u4u76/vVfAh8RPyKfNh9Lr1L/e9+GD6FPzU/Zn/XwEhA9kEgwYZCJgJ+wo/DGEN"
            + "YQ47D+8PfxDpEDARVBFZEUERDxHFEGgQ+g9+D/cOaQ7VDT4NpwwPDHkL5QpTCsQJOAmvCCcIoAcZ"
            + "B5IGCgaABfMEZQTTAz4DpwINAnEB1AA2AJj/+v5d/sL9Kv2U/AH8cPvj+lj60PlI+cL4Pfi29y/3"
            + "pvYa9oz1/PRp9NXzQPOs8hnyi/EE8YXwEvCu71zvHu/57u7uAe8074nvAPCc8FzxQPJI83H0ufUd"
            + "95v4LvrS+4H9OP/wAKYCUwT0BYMH/AhcCp4LwQzDDaAOWg/wD2IQsRDgEO4Q4BC4EHkQJRDAD00P"
            + "zw5IDrsNKg2XDAMMcAvfClAKxAk5CbEIKgilBx8HmgYTBosFAQV0BOUDUwO+AicCjgH0AFgAvf8i"
            + "/4f+7v1X/cP8Mfyi+xb7jPoE+n75+fh0+PD3avfj9lv20PVD9bT0JPSU8wTzdvLs8Wjx7fB98Bvw"
            + "yu+M72XvWO9n75Tv4u9R8OLwl/Fu8mjzgvS79RD3fvgA+pT7Nf3d/ogAMQLUA2wF8wZnCMMJAwsm"
            + "DCkNCg7IDmQP3Q80EGsQgxB/EGEQKxDhD4UPGw+kDiUOng0TDYUM9gtnC9kKTArCCTkJswgtCKkH"
            + "JQehBhwGlQUNBYME9gNmA9QCQAKqARIBeQDh/0j/sP4Z/oT98fxg/NL7R/u++jj6s/kv+az4Kfil"
            + "9yD3mvYS9on1/vRy9OXzWfPQ8kryyvFS8eXwhPA08Pfvz++/78rv8u858KDwKPHS8Z3yivOW9MD1"
            + "Bvdk+Nf5XPvu/Ij+JQDDAVsD6gRqBtcHLwltCo8Lkwx2DTkO2g5aD7gP+A8ZEB4QCRDcD5sPSA/m"
            + "DngO/w1/DfoMcQznC1wL0QpHCr8JOAmzCDAIrQcqB6gGJAagBRkFkQQGBHkD6gJYAsUBMAGaAAMA"
            + "bf/X/kL+r/0e/Y/8Avx4+/D6a/rn+WT54vhh+N/3XPfZ9lT2zfVF9b30NPSs8yfzpfIo8rTxSfHr"
            + "8JzwXvA28CTwK/BO8I/w7vBt8Q3yzfKt86z0yPX/9k74s/ko+6z8OP7K/1oB6AJtBOYFTQegCNwJ"
            + "/QoBDOcMrQ1TDtgOPg+FD64PvA+wD40PVQ8KD7AOSg7YDV8N4AxcDNYLTwvHCkEKuwk2CbMIMQiw"
            + "By8HrgYsBqkFJQWfBBYEjAP/AnAC3wFMAbkAJQCR//7+a/7Z/Ur9vPwx/Kj7Ifud+hr6mPkY+Zj4"
            + "GPiX9xb3k/YQ9ov1BvWB9P3ze/P98oTyE/Kq8U7xAPHD8JnwhfCK8Kjw4/A78bLxSPL98tHzw/TS"
            + "9fv2PPiS+fn6b/zu/XP/+AB7AvcDZwXJBhcITwlvCnMLWgwjDc4NWQ7FDhMPRA9aD1cPPA8ND8sO"
            + "eQ4aDrANPQ3DDEUMxAtBC70KOQq2CTQJsggyCLIHMwezBjMGsgUwBawEJQSdAxMDhgL4AWgB1wBF"
            + "ALT/I/+S/gL+dP3o/F/81/tR+876TPrM+U35zvhQ+NH3UvfS9lH20PVO9c30TPTO81Pz3fJu8gny"
            + "rvFh8SXx+vDl8ObwAPE28Yfx9vGD8i7z9/Pd9N71+vYt+HX5z/o2/Kj9If+aABMChgPuBEkGkwfI"
            + "COUJ6QrSC50MSw3bDU0Oog7aDvgO/Q7rDsQOig5ADukNhQ0ZDaYMLQywCzELsQowCrAJMAmxCDII"
            + "tAc2B7gGOga7BToFuAQ0BK4DJgOcAhACggH0AGUA1v9H/7j+Kv6e/RT9i/wF/IH7/vp++v/5gfkE"
            + "+Yf4CviN9xD3kfYT9pT1FvWZ9B70pvM088jyZPIM8sDxhPFZ8UHxQPFX8Yfx0vE58r3yX/Md9Pf0"
            + "7fX79iH4XPmo+gL8aP3U/kIAsQEaA3sEzwUTB0UIYAljCkwLGgzLDGAN1w0yDnIOlw6jDpkOeg5I"
            + "DgYOtg1aDfQMhgwTDJsLIAujCiYKqAkrCa4IMQi1BzkHvQZABsMFRAXEBEIEvgM4A7ACJwKcARAB"
            + "gwD3/2r/3f5R/sf9Pv23/DL8r/su+6/6Mfq0+Tj5vfhC+Mf3TPfQ9lT22fVd9eP0bPT384jzHvO9"
            + "8mbyHPLg8bTxnPGY8avx1vEb8nzy+PKQ80T0E/X99f/2GPhG+YX60/ss/Yz+8P9TAbQCDQRaBZkG"
            + "xgffCOEJywqaC04M5gxjDcMNCQ42DkoORw4wDgUOyw2CDSwNzQxlDPcLhAsOC5UKGwqgCSUJqggw"
            + "CLYHOwfBBkYGygVNBc8ETwTNA0oDxAI9ArUBKwGhABYAjP8B/3f+7/1n/eL8Xvzd+1373/pi+uf5"
            + "bPnz+Hn4APiH9w73lfYc9qP1LPW49Eb02fNz8xTzv/J18jnyDfLz8e3x/fEk8mTyvfIy88Hza/Qw"
            + "9Q/2BfcS+DP5Zvqn+/T8Sf6i//sAUgKjA+oEIwZMB2MIYwlNCh0L1AtvDPAMVg2iDdUN8A31DeUN"
            + "wg2PDUwN/gylDEMM2gtsC/oKhQoOCpcJHgmmCC4ItQc9B8QGSwbRBVYF2gRcBNwDWwPYAlMCzQFF"
            + "Ab0ANACt/yT/nP4V/pD9DP2K/An8i/sO+5L6GPqf+Sf5r/g4+MH3SvfT9l325/Vz9QH1k/Qp9MTz"
            + "aPMU88zykPJk8knyQfJN8nDyq/L+8mvz8vOT9E71IvYN9w74I/lK+n/7wPwK/lj/qAD2AT8DfgSy"
            + "BdcG6gfpCNIJowpcC/sLgAzrDDwNdQ2XDaINmQ1+DVENFg3ODHsMHwy8C1IL5Qp0CgEKjAkXCaEI"
            + "Kwi0Bz4HxwZPBtcFXgXkBGgE6gNrA+oCZwLkAV8B2QBSAMz/Rv/A/jv+t/01/bT8Nfy4+zz7wvpJ"
            + "+tH5W/nl+G/4+veF9xH3nfYq9rn1SfXd9Hb0FPS582fzIPPl8rnynfKS8pzyu/Lx8j7zpPMk9Lz0"
            + "bfU39hf3DfgW+TH6W/uR/M/9E/9ZAJ4B3wIYBEYFZgZ2B3MIWwktCucKiAsRDIAM1wwWDT4NUA1O"
            + "DTkNEw3fDJ0MUAz6C5wLOAvOCmEK8gmBCQ4JmwgnCLIHPgfJBlMG3QVmBe0EcwT3A3oD/AJ7AvoB"
            + "dwHzAG8A6/9n/+P+YP7e/V393fxg/OT7afvw+nn6A/qN+Rn5pfgy+L/3Tffb9mv2/PWP9Sb1wfRh"
            + "9Aj0uPNy8zjzC/Pu8uLy6fIE8zXzffPd81X05fSN9Uz2IvcO+Az5HPo6+2X8mP3S/g4ASgGDArUD"
            + "3gT5BQYHAAjoCLkJdQoYC6QLGAxzDLgM5Qz+DAIN9AzVDKcMawwkDNQLewsbC7cKTgriCXQJBAmT"
            + "CCIIsAc9B8oGVwbiBWwF9gR+BAQEiQMNA44CDwKPAQ0BiwAIAIf/Bf+D/gP+hP0G/Yr8D/yW+x77"
            + "qPoz+r/5TPna+Gn4+PeI9xj3qvY+9tT1bfUK9az0VvQH9MLziPNb8z3zL/M080zzefO88xX0hvQO"
            + "9a31ZPYw9xD4BPkJ+hz7PPxl/ZX+yP/7ACwCVwN6BJEFmQaSB3gISQkFCqsKOQuxCxEMWgyNDKwM"
            + "tgyuDJYMbgw5DPgLrAtZC/4Kngo5CtEJZgn5CIsIHAitBzwHywZZBuYFcwX+BIgEEASXAx0DoQIk"
            + "AqUBJgGmACUApv8m/6b+KP6q/S79s/w5/MH7S/vW+mP68Pl/+Q75n/gw+MH3VPfo9n72F/ay9VH1"
            + "9vSh9FP0D/TW86nzivN7833zkvO78/nzTfS39Df1zvV89j73Ffj++Pn5AvsX/Db9XP6G/7AA2QH+"
            + "AhoELAUxBicHCwjcCJkJQArRCksLsAv+CzYMWgxqDGkMVgw0DAUMyguECzYL4AqECiMKvwlXCe4I"
            + "gwgWCKgHOgfLBlsG6gV4BQUFkQQcBKUDLAOyAjcCuwE+AcAAQgDE/0b/yP5L/s/9VP3b/GP87Pt3"
            + "+wT7kfog+rD5QfnT+Gb4+veP9yX3vfZY9vX1l/U99er0nvRa9CL09fPV88XzxfPX8/zzNfSD9Of0"
            + "YfXw9ZX2Tvcb+Pv46/nq+vX7Cv0n/kj/aQCLAagCvwPMBMwFvwahB3IILwnXCWoK6ApQC6IL3wsJ"
            + "DB8MIwwWDPoL0QubC1sLEQvACmkKDAqsCUgJ4Qh5CA8IpAc3B8oGXAbtBX4FDAWaBCcEsgM7A8MC"
            + "SgLQAVUB2QBdAOH/Zf/p/m7+8/16/QL9i/wW/KP7MPu/+lD64fl0+Qf5nPgx+Mj3YPf79pf2N/ba"
            + "9YL1MfXm9KT0bPQ/9B/0DfQL9Br0PPRx9Lr0F/WK9RL2r/Zf9yP4+fjg+dX61vvh/PX9Df8mAEAB"
            + "VgJnA28EbAVbBjsHCwjICHEJBgqGCvEKSAuKC7gL0wvdC9YLwAucC2sLMQvsCqAKTQr1CZgJNwnU"
            + "CG4IBwieBzQHyQZdBvAFggUTBaIEMQS+A0kD1AJdAuQBawHyAHcA/v+D/wn/j/4X/p/9KP2z/D/8"
            + "zftc++z6fvoR+qX5OvnQ+Gj4APia9zf31fZ39hz2xvV29Sz16/S09If0ZvRT9FD0XPR69Kv07/RH"
            + "9bT1NPbJ9nL3Lfj6+Nf5wvq6+7z8xv3V/uj/+QAIAhMDFgQOBfsF2QanB2MIDQmkCSYKlQrvCjUL"
            + "aAuIC5cLlQuFC2YLOwsGC8YKfwowCtwJggklCcUIYgj+B5cHMAfHBl0G8gWGBRkFqgQ6BMkDVwPj"
            + "Am4C+AGBAQkBkQAYAKH/KP+w/jn+w/1O/dr8aPz3+4f7Gfus+kD61fls+QT5nfg3+NP3cfcS97X2"
            + "XPYI9rn1cfUx9fr0zfSs9Jj0k/Sd9Lj05fQk9Xf13fVX9uT2hfc4+Pz4z/my+qD7mfyb/aH+rP+1"
            + "AL4BwwLAA7UEngV5BkYHAgisCEQJyQk6CpcK4QoYCz0LUQtVC0kLMAsLC9oKnwpcChIKwglsCRMJ"
            + "tghWCPQHkAcrB8QGXAbzBYkFHgWxBEME1ANkA/ICfwILApYBIAGpADMAvf9G/9D+W/7m/XP9AP2P"
            + "/B/8sftE+9j6bvoF+p35NvnR+G34C/iq90338vab9kj2+/W09XX1PvUR9fD02/TU9Nz09PQd9Vj1"
            + "pvUG9nr2APeZ90T4//jK+aT6ift6/HL9cf5z/3UAeAF2Am4DXgREBR0G6AajB04I5ghtCeAJQAqO"
            + "CsoK8woMCxQLDgv6CtkKrQp4CjkK8wmnCVUJ/wimCEkI6geIByUHwQZbBvQFjAUiBbgETATeA3AD"
            + "AAOPAh0CqgE2AcEATQDZ/2T/7/57/gj+lv0l/bb8R/za+277BPub+jP6zfln+QT5ofhB+OL3hvct"
            + "99j2h/Y79vX1t/WB9VT1MvUc9RT1GvUv9VX1jPXU9S/2nfYc9673UfgE+cf5mPp1+138Tf1D/j7/"
            + "OQA0AS0CIAMLBO0ExAWNBkcH8QeLCBIJiAnrCTwKfAqpCsYK1ArSCsMKpwqACk8KFQrUCYwJPgnr"
            + "CJUIOwjeB4AHHwe9BlkG9AWOBSYFvQRTBOgDewMNA54CLgK9AUsB2ABmAPP/gP8O/5v+Kv65/Ur9"
            + "2/xu/AL8mPsv+8f6Yfr8+Zj5NvnV+Hb4Gfi/92j3FPfE9nn2Nfb39cH1lfVz9Vz1UvVW9Wn1i/W+"
            + "9QP2WPbA9jn3xPdf+Av5xvmO+mP7Qvwq/Rn+C/8AAPQA5wHVArwDmgRtBTQG7gaYBzEIuggyCZgJ"
            + "7AkvCmAKggqTCpcKjAp1ClMKJgrxCbMJbwklCdYIgwgsCNIHdgcYB7gGVgbzBY8FKgXDBFoE8QOG"
            + "AxoDrQI/As8BXwHvAH4ADACc/yv/uv5K/tv9bf0A/ZT8KvzB+1n78vqN+ir6x/ln+Qf5qvhP+Pb3"
            + "oPdO9wD3tvZz9jb2AfbU9bL1m/WP9ZL1ovXB9fD1MPaB9uP2Vvfa9274E/nG+Yb6U/sq/Ar98f3c"
            + "/sr/uACkAY0CbwNKBBoF3wWXBkAH2gdkCN0IRQmcCeIJGAo9ClMKWwpVCkMKJQr9CcwJkglSCQwJ"
            + "wAhwCBwIxQdsBxAHsgZTBvIFkAUsBccEYQT5A5ADJgO7Ak8C4QFzAQQBlQAmALf/SP/Z/mr+/f2Q"
            + "/ST9uvxR/On7gvsd+7n6V/r2+Zb5Ofnd+IP4LPjY94f3Ovfy9q/2c/Y+9hL28PXY9cv1zPXZ9fb1"
            + "IvZd9qn2Bvdz9/H3fvgb+cf5gPpF+xT87PzM/bD+l/9+AGUBSAImA/0DygSMBUMG6waFBxAIigj1"
            + "CE4JlwnQCfkJEwofCh4KEAr2CdMJpglxCTQJ8QipCF0IDAi4B2EHCAesBk8G8AWQBS4FywRnBAEE"
            + "mgMyA8gCXgLyAYYBGQGsAD4A0f9j//b+if4d/rL9R/3e/Hb8EPyr+0f75PqD+iP6xflp+Q/5tvhh"
            + "+A74vvdz9yz36vav9nv2T/Ys9hP2BvYE9hD2KvZS9or20vYp95H3CPiP+Cb5yvl7+jn7AfzR/Kn9"
            + "hv5n/0cAKAEGAuACsgN8BD0F8QWZBjMHvgc5CKUIAQlNCYkJtgnUCeQJ5wndCcgJqAl/CU4JFgnX"
            + "CJIISAj7B6oHVQf/BqYGSwbuBZAFMAXPBGwECASjAz0D1QJsAgMCmAEtAcIAVgDq/37/E/+n/j3+"
            + "0/1q/QL9nPw2/NL7b/sO+676UPrz+Zn5P/np+JT4Q/j096r3ZPck9+n2tfaK9mf2TfY/9jz2RvZd"
            + "9oL2tvb59kz3rvcg+KH4MfnO+Xj6Lvvv+7j8if1f/jn/EwDvAMcBnAJrAzIE7wSiBUkG4gZuB+oH"
            + "WAi2CAQJQwlzCZUJqQmvCaoJmQl9CVkJKwn3CLsIeggzCOkHmwdJB/UGngZFBusFjwUxBdEEcQQP"
            + "BKsDRwPhAnoCEwKqAUEB1wBsAAIAmf8u/8X+W/7z/Yz9Jf3A/Fz8+fuX+zf72fp8+iH6x/lv+Rr5"
            + "x/h2+Cn44Peb91z3Ivfv9sP2oPaG9nf2cvZ69o/2sfbi9iH3b/fM9zj4s/g9+dP5d/om+9/7ovxr"
            + "/Tv+Dv/j/7gAjAFcAiYD6gOlBFYF+wWUBh8HnQcLCGsIvAj+CDEJVgluCXgJdwlqCVIJMQkICdcI"
            + "nwhhCB4I1geLBzwH6gaWBkAG5wWNBTEF1AR1BBUEswNRA+0CiAIiArsBUwHrAIIAGgCy/0n/4f55"
            + "/hL+rP1H/eP8gPwf/L/7YPsD+6f6Tfr0+Z75Svn4+Kn4XfgV+NH3k/dZ9yf3+/bY9r72rfao9q72"
            + "wPbg9g33SPeS9+r3UfjG+En52vl3+h/70fuN/FD9Gf7m/rX/hABSAR4C5QKlA10EDAWwBUgG0wZR"
            + "B8EHIgh1CLoI8AgYCTMJQQlECToJJwkKCeQItwiCCEgICAjDB3sHLgffBo0GOQbjBYsFMQXVBHgE"
            + "GgS6A1oD9wKUAjACywFlAf8AmAAxAMv/ZP/9/pf+Mf7M/Wn9Bv2k/ET85fuH+yv70fp4+iH6zPl5"
            + "+Sj52viQ+En4BvjI95D3Xfcy9w/39Pbj9tz24Pbw9g33N/dv97T3CPhq+Nr4V/nh+Xj6GfvF+3r8"
            + "Nv35/cD+if9SABwB4wGlAmIDFwTEBGYF/gWJBgcHeAfbBzAIdgivCNsI+QgLCRAJCwn7COIIwAiW"
            + "CGUILgjxB68HagcgB9MGhAYyBt4FiAUwBdYEewQfBMEDYgMCA6ACPgLaAXYBEgGsAEcA4/99/xj/"
            + "s/5P/uz9if0o/cf8aPwL/K77U/v6+qL6TPr4+af5V/kL+cH4e/g6+Pz3xfeT92j3RPcp9xf3D/cS"
            + "9yD3Ovdh95X31/cm+IP47vhl+er5evoV+7v7afwf/dv9nP5f/yMA6ACqAWkCIgPVA38EIAW2BUAG"
            + "vwYwB5QH6wc0CHAIngi/CNQI3QjcCM8IugibCHUIRwgTCNoHmwdYBxEHxwZ6BioG2AWEBS8F1wR+"
            + "BCMExwNqAwsDrAJLAukBhwEkAcAAXQD6/5b/Mv/P/mz+Cv6p/Un96vyM/C/81Pt6+yL7zPp3+iT6"
            + "1PmF+Tr58vit+Gz4L/j498f3nPd49133SvdB90L3Tvdm94r3u/f590T4nPgC+XT58/l9+hP7svta"
            + "/Ar9wP16/jj/+P+2AHQBLwLkApQDPATbBHAF+gV4BuoGUAeoB/MHMQhiCIYIngirCKwIowiRCHYI"
            + "UwgpCPgHwgeGB0YHAge6Bm8GIgbSBYAFLQXXBIAEJwTNA3EDFAO2AlcC+AGXATYB1ABxAA8Arv9M"
            + "/+r+if4o/sj9af0L/a/8U/z5+6H7Svv0+qH6T/oA+rP5aPkh+d34nfhh+Cv4+vfP96v3j/d893L3"
            + "cvd895L3s/fh9xv4Yvi2+Bf5hPn9+YL6Efuq+0z89vym/Vv+E//O/4cAQAH3AakCVgP7A5gELAW2"
            + "BTQGpgYMB2YHswfzByYITQhoCHgIfQh3CGkIUQgxCAoI3QepB3EHMwfyBq0GZAYZBswFfAUqBdYE"
            + "gQQqBNIDeAMdA8ECYwIFAqYBRgHmAIYAJQDF/2T/BP+k/kX+5v2J/Sz90fx3/B78xvtw+xz7yvp5"
            + "+iv63/mW+U/5DPnN+JL4XPgs+AH43ffB9633oveg96n3vPfb9wb4PfiA+ND4LPmU+Qj6h/oR+6T7"
            + "QPzk/I79Pv7x/qb/WgAPAcIBcAIaA70DWATqBHMF8QVkBsoGJQdzB7UH6wcVCDMIRghOCEsIQAgr"
            + "CA8I6wfBB5AHWwcgB+EGnwZZBhAGxAV3BScF1QSCBCwE1gN+AyUDygJvAhICtQFXAfgAmQA6ANz/"
            + "fP8e/7/+Yf4E/qj9TP3y/Jn8Qfzr+5b7Q/vy+qL6VfoK+sL5fPk6+fz4wviM+Fz4MvgO+PL33ffR"
            + "98731ffm9wP4K/he+J746fhB+aT5E/qN+hL7n/s2/NT8ef0i/tD+gP8wAOAAjwE6AuACgQMaBKsE"
            + "MgWwBSIGigbmBjUHeQexB90H/gcTCB4IHwgXCAYI7QfMB6QHdwdEBwwH0AaQBkwGBga9BXEFIwXT"
            + "BIIELgTaA4MDLAPTAnkCHgLDAWYBCQGsAE4A8v+U/zb/2f59/iH+xv1s/RL9u/xk/A/8u/tp+xn7"
            + "y/p++jT67fmp+Wf5Kvnw+Lv4jPhi+D74IfgM+P/3+/cA+BD4KvhP+H/4vPgD+Vf5tfkg+pT6E/uc"
            + "+y38xfxk/Qn+sf5c/wcAswBeAQUCqQJHA94DbQTzBHAF4wVLBqcG+AY+B3gHpgfJB+IH8AfzB+4H"
            + "4AfKB6wHiAddBy0H+Aa+BoEGQAb8BbQFawUfBdEEgQQwBN0DiAMzA9wCgwIqAtABdQEaAb4AYgAG"
            + "AKv/Tv/z/pf+Pf7j/Yr9Mv3c/Ib8Mvzf+477P/vy+qf6XvoX+tT5lPlX+R756vi6+JD4bPhP+Dr4"
            + "LPgn+Cv4OPhQ+HP4oPjZ+B35bPnH+Sz6nPoW+5n7Jfy4/FL98f2U/jr/4v+JAC8B0wFzAg8DowMx"
            + "BLYEMwWlBQ0Gaga9BgQHPwdwB5UHsAfBB8gHxQe6B6cHjAdrB0MHFgfjBqwGcQYyBvEFrAVkBRoF"
            + "zgSBBDEE4AONAzkD4wKNAjUC3QGEASoB0AB1ABoAwf9m/wv/sv5Y/gD+qP1R/fz8p/xU/AP8s/tl"
            + "+xj7zvqG+kH6/vm/+YP5SvkX+ej4vvia+H34Z/hY+FL4VPhg+Hb4lvjB+Pb4N/mC+dn5Ovql+hr7"
            + "mPse/K38Qf3b/Xn+G/++/2AAAwGjAUAC2QJrA/cDewT3BGkF0QUvBoIGygYIBzoHYgd/B5IHnAec"
            + "B5QHhAdsB04HKQf+Bs4GmgZhBiUG5QWiBV0FFQXLBH8EMQTiA5EDPgPrApYCQALpAZIBOQHhAIgA"
            + "LgDW/33/JP/L/nP+HP7F/XD9G/3I/Hb8JvzX+4r7Pvv1+q76afoo+un5rvl2+UP5FPnr+Mf4qfiT"
            + "+IP4fPh9+Ij4m/i5+OH4FPlR+Zj56/lH+q76HvuY+xn8ovwy/cf9YP79/pv/OQDYAHUBDwKlAjUD"
            + "vwNCBLwELgWWBfUFSQaSBtEGBQcvB08HZAdxB3QHbgdhB0wHMAcOB+YGuQaHBlEGFwbZBZkFVQUP"
            + "BccEfQQxBOMDlANEA/ICngJKAvUBnwFIAfEAmQBBAOv/k/87/+T+jf43/uL9jf06/ej8l/xH/Pr7"
            + "rftj+xv71fqR+lD6EvrY+aH5bvk/+Rb58vjV+L74rvim+Kb4rvjA+Nz4Afkx+Wr5r/n9+Vb6uPok"
            + "+5j7FfyZ/CT9tP1I/uD+e/8VALAASQHgAXMCAQOJAwoEhAT1BF0FvAUQBlsGmwbRBv0GHwc3B0UH"
            + "SwdIBz4HKwcSB/MGzQajBnMGQAYIBs0FjgVNBQkFwwR7BDEE5QOXA0gD+AKmAlQCAAKrAVYBAQGq"
            + "AFQA//+o/1L//P6m/lH+/f2q/Vj9B/23/Gn8HPzR+4f7QPv7+rj6ePo7+gH6yvmY+Wr5Qfkd+f/4"
            + "6PjX+M74zfjU+OT4/vgh+U35hPnF+RD6ZPrC+ir7mvsS/JH8F/2i/TL+xv5c//P/iQAfAbIBQwLO"
            + "AlQD1ANNBL0EJQWEBdkFJQZmBp4GywbvBgkHGgcjByIHGgcLB/QG1wa1Bo0GYAYuBvkFwAWEBUQF"
            + "AwW+BHgELwTlA5kDTAP9Aq4CXAIKArgBZAEQAbsAZgARAL3/aP8T/7/+a/4Y/sb9df0l/df8ifw9"
            + "/PP7q/tk+yD73vqf+mL6Kfrz+cH5lPlr+Uf5KfkR+QD59vj0+Pr4CPkf+UD5avme+dv5Ivpz+s36"
            + "MPuc+xD8ivwM/ZL9Hv6t/j//0v9kAPYAhwEUAp4CIgOgAxcEhwTvBE0FowXvBTIGawaaBsAG3Abw"
            + "BvoG/Qb3BuoG1ga8BpwGdgZLBhwG6QWyBXgFOwX7BLkEdAQuBOUDmwNQAwMDtAJlAhQCwwFxAR4B"
            + "ywB3ACQA0f99/yr/1/6E/jP+4v2S/UP99fyp/F78FfzN+4j7RPsD+8X6ifpQ+hv66vm8+ZT5cPlS"
            + "+Tr5KPkd+Rr5Hvkr+UD5X/mG+bf58vk1+oP62fo4+5/7DvyF/AH9hP0L/pb+I/+y/0EA0ABdAegB"
            + "bwLxAm0D4wNSBLoEGAVuBbsF/wU5BmoGkQawBsUG0gbXBtQGyQa4BqAGggZfBjcGCgbZBaUFbQUy"
            + "BfQEswRxBCwE5QOdA1MDBwO7Am0CHgLOAX0BLAHaAIgANgDk/5L/QP/u/p3+TP79/a79YP0T/cj8"
            + "fvw2/O/7qvto+yj76vqv+nf6QvoR+uT5vPmY+Xr5YflP+UP5P/lC+U35Yfl9+aL50fkI+kj6kvrl"
            + "+kD7o/sO/ID8+Px2/fn9gP4J/5T/HwCrADUBvQFBAsICPAOxAx8EhgTkBDsFiAXNBQgGOgZjBoQG"
            + "mwaqBrEGsAaoBpkGhAZpBkgGIgb4BckFlwVhBSgF7AStBGwEKQTkA54DVQMMA8ACdAInAtgBiQE5"
            + "AekAmABHAPf/pv9V/wX/tf5l/hf+yf18/TH95vyd/Fb8EPzM+4v7S/sO+9T6nPpo+jj6C/rj+b/5"
            + "ofmI+XX5aflk+Wb5b/mB+Zv5vvnq+R76XPqi+vH6SPuo+w78fPzx/Gr96f1r/vH+eP8AAIgADwGU"
            + "ARYClAINA4ED7gNUBLIECAVWBZsF2AULBjYGWAZyBoMGjAaNBogGewZoBk8GMQYNBuUFuAWIBVQF"
            + "HQXjBKcEaAQmBOMDngNXAw8DxgJ7Ai8C4gGVAUYB9wCoAFgACQC6/2r/G//M/n7+MP7k/Zj9Tf0E"
            + "/bz8dfwx/O77rftu+zL7+PrB+o76Xfox+gn65vnH+a75m/mO+Yj5ifmR+aH5ufna+QP6Nfpv+rL6"
            + "/vpR+637EPx6/Or8X/3a/Vj+2v5d/+L/ZgDqAG0B7AFoAt8CUQO9AyMEgQTXBCUFawWoBd0FCQYt"
            + "BkgGWwZnBmoGZwZcBkwGNQYZBvgF0gWoBXkFSAUSBdoEoARiBCME4QOeA1kDEgPKAoECNwLrAZ8B"
            + "UgEFAbcAaQAaAM3/fv8w/+P+lv5J/v79s/1p/SH92vyU/FD8DvzO+5D7VPsb++X6svqC+lb6L/oL"
            + "+u350/nA+bL5q/mr+bL5wPnX+fX5HPpL+oL6wvoL+1v7s/sS/Hj85PxW/cz9R/7E/kT/xv9GAMcA"
            + "RwHEAT4CswIkA44D8wNRBKcE9QQ8BXoFsAXdBQIGHwY0BkIGRwZGBj4GMAYbBgEG4gW+BZYFagU6"
            + "BQcF0QSYBF0EHwTfA54DWgMVA88ChwI+AvQBqgFeARIBxQB4ACsA3/+S/0X/+f6t/mH+F/7N/YX9"
            + "Pf33/LL8b/wu/O/7sft3+z77CPvW+qf6e/pT+jD6Efr4+eT51vnO+cz50vnf+fT5EPo1+mH6lvrT"
            + "+hj7Zfu5+xT8d/zf/E39v/02/rD+LP+q/ygApgAjAZ0BFQKIAvcCYQPFAyIEeATHBA0FTAWDBbIF"
            + "2AX3BQ4GHQYlBiUGHwYTBgEG6QXMBasFhQVbBS0F/ATHBJAEVwQbBN0DnQNbAxcD0wKMAkUC/QGz"
            + "AWkBHgHTAIgAPADx/6X/Wf8O/8P+ef4w/uf9n/1Z/RT90PyO/E38D/zS+5j7YPsr+/n6yvqf+nf6"
            + "VPo1+hz6B/r4+fD57fny+f35EPor+k36d/qp+uT6Jftv+8D7GPx2/Nv8Rf20/Sf+nf4W/5H/CwCG"
            + "AAABeAHtAV8CzQI1A5gD9ANKBJkE4AQgBVcFhwWvBc8F6AX4BQIGBQYBBvcF5wXRBbYFlwVzBUsF"
            + "HwXwBL0EiARQBBYE2gObA1sDGQPWApECSwIEAr0BdAErAeEAlgBMAAEAuP9t/yP/2f6Q/kj+AP65"
            + "/XT9MP3t/Kv8bPwu/PL7uPuB+037G/vt+sL6mvp3+ln6P/oq+hv6EfoO+hH6G/ot+kX6ZvqN+r36"
            + "9Poz+3r7x/sc/Hf82Pw+/an9Gf6M/gH/eP/w/2cA3wBUAccBNwKjAgoDbAPIAx0EbAS0BPQELAVd"
            + "BYYFqAXCBdQF4AXlBeMF2gXMBbkFoAWDBWEFOwURBeQEswSABEoEEQTWA5oDWwMbA9kClgJRAgwC"
            + "xQF+ATYB7QCkAFsAEgDJ/4D/N//v/qb+X/4Y/tP9jv1L/Qn9yPyJ/Ez8EfzY+6L7bvs9+w/75Pq9"
            + "+pr6e/ph+kz6PPoy+i76MPo5+kn6YPp++qP60PoF+0H7hfvP+yD8ePzV/Dj9oP0M/nv+7f5h/9b/"
            + "SgC/ADIBowERAnsC4QJCA50D8gNABIgEyQQCBTQFXgWBBZwFsAW+BcQFxAW+BbIFoQWKBW4FTgUq"
            + "BQIF1wSoBHcEQgQMBNIDlwNaAxwD2wKaAlcCEwLOAYgBQQH6ALIAagAiANv/k/9L/wP/vP52/jD+"
            + "7P2o/Wb9JP3l/Kf8avww/Pj7wvuO+177MPsG+9/6vPqd+oP6bfpd+lL6TfpO+lb6ZPp5+pb6ufrk"
            + "+hb7T/uQ+9f7Jfx5/NT8M/2X/QD+bP7a/kv/vf8uAKAAEQGAAewBVAK5AhkDcwPIAxYEXgSeBNgE"
            + "CwU2BVoFdwWNBZwFpAWmBaIFmAWIBXMFWgU8BRoF9ATKBJ0EbQQ7BAYEzgOVA1kDHAPdAp0CXAIZ"
            + "AtUBkQFLAQYBvwB4ADIA7P+l/17/F//S/oz+SP4E/sH9gP0//QD9w/yH/E78Fvzh+677fvtQ+yb7"
            + "APvd+r76pPqO+n36cvps+mz6c/p/+pP6rfrP+vf6J/te+5v74Psr/Hz80/wv/ZD99f1d/sn+Nv+l"
            + "/xQAgwDxAF4ByAEvApIC8QJKA54D7AM0BHUEsATjBA8FNAVTBWoFegWEBYgFhgV9BXAFXQVFBSkF"
            + "CQXlBL0EkgRkBDME/wPKA5IDWAMcA98CoAJgAh8C3QGZAVUBEQHMAIYAQQD8/7b/cP8r/+b+ov5e"
            + "/hv+2v2Z/Vr9G/3f/KT8a/w0/P/7zfud+3D7R/sg+/363/rE+q76nfqR+or6ifqP+pr6rPrF+uT6"
            + "C/s4+2z7p/vp+zH8f/zS/Cv9if3r/VD+uP4j/4///P9nANMAPgGmAQsCbQLKAiMDdgPEAwwETQSI"
            + "BLwE6QQPBS4FRwVZBWUFagVpBWMFVwVGBTEFFgX4BNYEsASGBFoEKwT5A8UDjgNWAxwD4AKjAmQC"
            + "JALjAaIBXwEcAdgAlABPAAoAx/+C/z7/+v63/nT+Mv7y/bL9c/02/fr8wPyI/FH8Hfzr+7z7j/tm"
            + "+0D7Hfv++uT6zfq8+q/6qPqm+qr6tfrF+tz6+voe+0n7e/uz+/L7N/yC/NP8KP2D/eL9RP6p/hH/"
            + "ev/k/00AtgAeAYUB6AFIAqUC/AJPA5wD5AMlBGAElQTDBOoECwUlBTgFRQVMBU0FSQU/BTAFHAUD"
            + "BecExgSiBHoEUAQiBPIDvwOLA1QDGwPhAqUCaAIpAuoBqQFoASYB4wCgAF0AGgDX/5T/Uf8O/8v+"
            + "iv5J/gn+yv2M/VD9Ff3b/KT8bvw6/An82vuu+4X7X/s8+x77A/vs+tr6zfrF+sP6xvrP+t768/oP"
            + "+zH7WvuK+8D7/Ps+/Ib81Pwm/X792f05/pv+//5l/83/MwCaAAABZQHGASUCgALXAikDdgO9A/8D"
            + "OgRvBJ4ExgToBAMFGAUmBS8FMQUuBSYFGQUHBfAE1QS2BJQEbgRFBBkE6wO6A4cDUQMaA+ECpwJr"
            + "Ai4C8AGxAXEBMAHuAK0AawAoAOf/pf9i/yH/3/6f/l/+IP7i/aX9af0v/fb8v/yK/Ff8Jvz4+8z7"
            + "o/t9+1v7PPsh+wr7+Prr+uL63/rh+un69voK+yT7Rftr+5n7zPsG/EX8ivzV/CX9ef3S/S7+jf7v"
            + "/lL/t/8bAIAA5ABGAaYBAwJdArMCBANQA5gD2QMVBEoEeQSiBMUE4QT3BAcFEQUWBRQFDgUCBfIE"
            + "3QTEBKcEhgRiBDoEEATjA7QDggNOAxkD4QKoAm4CMgL1AbcBeQE5AfkAuAB4ADYA9v+1/3T/M//z"
            + "/rP+dP42/vn9vf2C/Uj9EP3a/KX8c/xC/BT86fvB+5v7efta+z/7KPsV+wf7/vr6+vv6AvsO+yH7"
            + "OftY+337qPvZ+xD8TfyP/Nf8JP12/cv9Jf6B/uD+QP+i/wQAZgDIACgBhwHiATsCkALgAiwDcwO0"
            + "A/ADJgRVBH8EowTABNcE6QT0BPoE+gT1BOsE3ATJBLIElwR4BFUELwQHBNsDrgN9A0sDFwPhAqkC"
            + "cAI2AvoBvgGAAUIBAwHEAIQARAAEAMX/hf9F/wb/x/6J/kz+D/7U/Zr9Yf0q/fT8wPyO/F78MfwG"
            + "/N77uPuW+3f7XPtF+zL7JPsa+xX7Ffsb+yb7N/tO+2v7jvu3++X7GvxV/JX82vwk/XP9xf0c/nX+"
            + "0v4w/4//7/9OAK4ADAFpAcMBGgJuAr0CCQNPA5ADzAMCBDIEXQSBBJ8EuATKBNcE3gTgBN0E1ATH"
            + "BLYEoASGBGkESAQkBP0D0wOnA3gDSAMVA+ACqgJyAjkC/wHEAYgBSwENAc8AkABRABIA1P+V/1b/"
            + "GP/a/p3+Yf4l/uv9sf15/UP9Df3a/Kn8efxM/CL8+vvV+7P7lPt5+2L7Tvs/+zX7L/sv+zT7PvtN"
            + "+2P7fvuf+8b78vsl/F38mvzd/CT9cP3A/RT+a/7E/iD/fP/a/zcAlADxAEwBpAH6AU0CmwLmAiwD"
            + "bQOpA98DEAQ7BGAEfwSZBKwEugTDBMYExAS+BLIEogSOBHYEWgQ7BBkE8wPLA6ADcwNEAxID3wKq"
            + "AnQCPAIDAskBjgFTARYB2QCcAF4AIADj/6X/Z/8q/+3+sf51/jv+Af7I/ZH9W/0m/fT8w/yU/Gf8"
            + "PfwW/PH7z/uw+5X7fvtq+1v7UPtK+0j7TPtV+2P7d/uQ+7D71fv/+zD8Zfyg/OD8Jf1u/bz9Df5h"
            + "/rj+Ef9r/8b/IQB8ANcAMAGHAdsBLQJ7AsQCCgNLA4YDvQPuAxkEPwRfBHoEjwSeBKgErQSsBKcE"
            + "nQSPBHwEZgRLBC4EDQTpA8IDmQNtAz8DDwPeAqoCdQI/AgcCzgGVAVoBHwHjAKcAagAtAPH/tP94"
            + "/zv///7E/on+T/4W/t/9qP1z/T/9Df3d/K78gvxY/DH8DPzq+8z7sfuZ+4X7dvtq+2P7Yftk+2z7"
            + "efuL+6P7wfvk+wz8Ovxu/Kf85Pwn/W39uP0G/lj+rP4C/1r/s/8MAGUAvgAVAWoBvgEOAlsCpALp"
            + "AikDZQObA80D+QMfBEAEXARxBIIEjQSTBJQEkASIBHsEagRVBDwEIAQBBN4DuQORA2cDOwMMA9wC"
            + "qgJ2AkECCwLTAZsBYQEnAe0AsQB2ADoA///D/4j/TP8R/9f+nf5k/iz+9P2//Yr9V/0l/fb8yPyc"
            + "/HL8S/wn/AX85/vM+7T7oPuQ+4T7fPt6+3v7gvuO+5/7tvvS+/P7GvxG/Hf8rfzp/Cj9bf21/QH+"
            + "UP6h/vX+S/+h//n/TwClAPsATwGhAfABPAKEAskCCQNEA3sDrAPZAwAEIQQ+BFQEZgRyBHoEfAR6"
            + "BHMEZwRYBEQELQQTBPUD1AOwA4oDYQM2AwkD2gKpAncCQwIOAtgBoAFoAS8B9gC8AIEARgAMANL/"
            + "l/9c/yL/6f6w/nj+QP4K/tX9of1u/T39Dv3h/LX8jPxl/EH8IPwB/Ob7zvu6+6r7nfuV+5L7k/uY"
            + "+6P7s/vI++L7Avwn/FH8gPy0/O38K/1s/bL9/P1I/pf+6f48/5D/5f86AI4A4gA1AYUB0wEeAmUC"
            + "qQLpAiQDWwOMA7kD4QMDBCAEOARKBFgEYARkBGMEXQRUBEUENAQeBAUE6APJA6cDggNaAzEDBQPX"
            + "AqgCdwJEAhEC3AGlAW4BNwH+AMUAjABSABgA4P+m/2z/M//6/sL+i/5U/h/+6v23/YX9Vf0m/fn8"
            + "zvyl/H/8W/w6/Bv8APzo+9T7w/u2+677qfup+677uPvH+9r78/sR/DT8XPyJ/Lv88vwt/W39sP33"
            + "/UH+jv7d/i7/gP/T/yUAeADKABsBagG3AQECRwKLAsoCBQM7A20DmgPCA+UDAwQcBC8EPgRHBEwE"
            + "TQRIBEAEMwQjBA8E9wPcA74DnQN6A1QDKwMBA9UCpwJ3AkYCEwLfAaoBdAE+AQcBzwCWAF4AJQDt"
            + "/7T/fP9D/wz/1P6e/mj+M/7//c39m/1r/T39Ef3m/L78mPx0/FP8Nfwa/AL87fvc+8/7xvvB+8D7"
            + "xPvN+9r77PsE/CD8Qfxo/JP8w/z3/DD9bv2v/fP9O/6F/tL+If9x/8L/EgBjALMAAwFQAZwB5QEq"
            + "Am0CrALmAh0DTwN8A6QDyAPmAwAEFAQkBC8ENQQ2BDMELAQhBBIE/wPpA88DswOTA3EDTQMmA/0C"
            + "0gKlAnYCRgIVAuIBrwF6AUUBDgHYAKAAaQAxAPr/wv+L/1P/HP/m/rD+e/5H/hT+4v2x/YL9VP0o"
            + "/f781vyw/I38bPxO/DP8G/wG/PT75/vd+9j71vvZ++H77fv++xT8L/xP/HP8nfzL/P38NP1v/a79"
            + "8P01/n7+yP4V/2L/sf8AAE8AnQDrADcBggHJAQ4CUAKOAskC/wIxA14DhwOrA8oD5AP6AwoEFgQd"
            + "BCAEHgQZBA8EAQTvA9sDwwOnA4kDaQNFAyAD+ALOAqMCdgJHAhcC5QGzAX8BSwEWAeAAqgBzAD0A"
            + "BgDQ/5n/Y/8s//f+wv6N/lr+KP72/cb9mP1q/T/9Ff3u/Mj8pfyE/Gb8S/wz/B78DPz++/T77vvs"
            + "++779fsA/BD8Jfw+/Fz8f/ym/NL8A/04/XH9rf3t/TD+dv6//gn/Vf+i/+//OwCIANQAHwFoAa8B"
            + "8wE0AnICrALiAhQDQQNqA48DrgPJA+AD8QP+AwYECgQKBAUE/APwA+ADzAO2A5wDfwNgAz4DGgPz"
            + "AssCoAJ0AkcCGALoAbYBhAFRAR0B6ACzAH4ASAASAN3/p/9x/zz/B//T/qD+bf47/gr+2/2t/YD9"
            + "Vf0s/QX94Py9/Jz8fvxj/Ev8Nvwk/Bb8C/wE/AL8A/wJ/BP8Ivw1/E38afyL/LD82/wJ/Tz9c/2t"
            + "/ev9LP5w/rb+/v5I/5P/3v8pAHQAvwAIAVABlQHZARkCVgKQAsUC9wIlA04DcwOTA68DxgPYA+YD"
            + "7wP0A/UD8QPqA98D0AO+A6kDkAN1A1cDNgMTA+4CxwKeAnMCRwIZAuoBugGJAVYBJAHwALwAhwBT"
            + "AB4A6v+1/4D/S/8X/+T+sf5//k7+Hv7v/cL9lv1r/UL9G/33/NT8tPyW/Hv8YvxN/Dv8Lfwh/Br8"
            + "F/wY/Bz8Jvwz/EX8XPx3/Jb8uvzj/BD9QP11/a396f0o/mr+rv70/jz/hf/O/xcAYQCqAPIAOAF9"
            + "Ab8B/gE7AnQCqgLbAgkDMwNYA3gDlAOsA78DzgPYA94D4APeA9gDzgPAA7ADmwOEA2oDTQMuAwwD"
            + "6QLDApsCcQJGAhoC7AG9AY0BXAEqAfcAxACRAF0AKQD2/8L/jv9a/yf/9P7C/pH+Yf4x/gP+1v2r"
            + "/YH9WP0y/Q396/zK/K38kvx5/GT8UvxD/Df8MPws/Cz8MPw4/ET8Vfxq/IT8ovzF/Ov8Fv1F/Xj9"
            + "rv3o/SX+ZP6m/uv+MP93/7//BgBOAJYA3AAhAWUBpgHlASECWQKPAsAC7gIXAz0DXgN7A5MDpwO2"
            + "A8IDyQPMA8sDxgO9A7EDoQOOA3gDYANEAyYDBgPjAr4CmAJvAkYCGgLtAb8BkAFhATAB/gDMAJoA"
            + "ZwA0AAEAz/+c/2n/Nv8E/9P+o/5z/kT+Fv7q/b/9lf1t/Uf9I/0B/eH8w/yo/JD8evxo/Fn8TfxF"
            + "/ED8QPxD/Er8Vfxl/Hn8kfyu/M/89Pwd/Ur9e/2v/ef9Iv5g/qD+4v4m/2v/sf/3/zwAggDHAAsB"
            + "TgGOAcwBBwI/AnQCpgLTAv0CIwNEA2EDegOPA58DqwOzA7cDtwOzA6wDoQOTA4EDbANVAzsDHgP/"
            + "At0CugKUAm0CRAIaAu8BwgGUAWUBNQEFAdQAogBwAD4ADADb/6n/d/9F/xT/4/60/oT+Vv4p/v39"
            + "0/2q/YL9XP04/Rf99/zZ/L78pvyR/H78b/xi/Fr8VfxT/Fb8XPxm/HX8iPyf/Lr82fz9/CT9T/1+"
            + "/bH95/0g/lv+mf7a/hv/X/+j/+f/KwBwALQA9gA3AXcBtAHuASYCWwKMArkC4wIJAysDSANiA3cD"
            + "iAOVA54DowOkA6EDmwORA4QDdANgA0oDMQMVA/cC1wK1ApECawJDAhoC8AHEAZcBaQE7AQsB2wCr"
            + "AHoASAAXAOf/tf+E/1P/I//z/sT+lv5o/jz+EP7m/b79l/1x/U79LP0M/e/81Py8/Kb8k/yE/Hf8"
            + "bvxo/Gb8aPxu/Hf8hfyW/Kz8xvzj/AX9K/1V/YL9s/3n/R7+V/6U/tL+Ev9T/5b/2f8bAF4AoADi"
            + "ACIBYAGdAdYBDQJCAnICoALKAvACEgMwA0oDYANyA38DiQOPA5EDjwOKA4EDdQNmA1QDPwMnAw0D"
            + "8ALRArACjQJoAkICGgLwAcYBmgFtAT8BEQHiALIAggBSACIA8v/C/5H/Yf8y/wP/1P6m/nr+Tv4j"
            + "/vn90f2q/YX9Yv1B/SH9BP3p/NH8u/yp/Jn8jPyC/Hz8efx6/H/8iPyU/KX8ufzS/O78Dv0y/Vr9"
            + "hv21/ef9HP5U/o7+y/4J/0n/if/L/wsATQCOAM4ADQFKAYYBvwH1ASkCWgKHArEC1wL5AhgDMgNJ"
            + "A1sDagN0A3sDfgN+A3kDcgNnA1kDSAM0Ax0DBAPoAsoCqwKJAmUCQAIZAvEBxwGcAXEBRAEXAekA"
            + "ugCLAFsALAD9/87/nv9v/0D/Ev/k/rf+iv5f/jX+DP7k/b79mf12/VX9Nv0Z/f785vzQ/L38rfyg"
            + "/Jb8j/yM/Iz8kPyY/KT8s/zG/N38+PwX/Tr9YP2K/bf96P0b/lH+iv7E/gH/P/9+/73//v89AHwA"
            + "uwD5ADUBcAGoAd4BEQJCAm8CmAK/AuECAAMbAzIDRQNUA2ADZwNrA2wDaQNiA1gDSwM7AygDEwP7"
            + "AuECxAKlAoQCYgI+AhgC8QHIAZ4BdAFIARwB7wDBAJMAZAA2AAcA2f+q/3z/Tv8g//P+x/6b/nD+"
            + "R/4e/vf90f2t/Yr9af1K/S39E/36/OX80fzB/LT8qfyi/J/8nvyh/Kj8s/zB/NP86fwD/SD9Qv1m"
            + "/Y/9uv3p/Rv+T/6G/r7++f41/3P/sf/v/y0AawCpAOYAIQFbAZIByAH6ASoCVwKBAqcCygLpAgQD"
            + "GwMvAz8DSwNUA1kDWgNYA1IDSgM+Ay8DHQMJA/IC2QK9Ap8CgAJeAjsCFwLwAckBoAF3AUwBIQH1"
            + "AMgAmwBtAD8AEQDk/7b/if9b/y7/Av/W/qv+gf5Y/jD+Cf7k/cD9nf19/V79Qf0n/Q79+fzl/NX8"
            + "x/y9/LX8sfyw/LL8uPzC/M/84Pz1/A79Kv1J/W39k/29/er9Gv5N/oL+uf7y/i3/aP+l/+L/HgBb"
            + "AJgA0wANAUYBfQGyAeQBEwJAAmkCkAKyAtIC7QIFAxoDKgM3A0EDRgNIA0cDQwM7AzADIgMSA/8C"
            + "6QLRArYCmgJ7AlsCOQIVAvABygGiAXkBUAElAfoAzgCiAHUASAAbAO//wv+V/2j/PP8Q/+X+u/6R"
            + "/mn+Qf4b/vb90v2w/ZD9cf1V/Tr9Iv0M/fn86Pza/M/8x/zD/MH8w/zI/NH83fzt/AH9GP0z/VH9"
            + "c/2Y/cH97P0a/kv+f/60/uv+JP9e/5n/1f8QAEwAhwDBAPoAMgFoAZwBzgH9ASkCUwJ5ApwCuwLX"
            + "AvACBQMWAyMDLQM0AzcDNwMzAywDIwMWAwYD9ALfAsgCrwKUAnYCVwI2AhMC7wHKAaMBfAFTASoB"
            + "/wDUAKkAfQBRACUA+f/N/6H/df9J/x7/9P7K/qH+ef5S/iz+B/7k/cP9ov2E/Wj9Tv01/SD9DP37"
            + "/O384vzZ/NT80vzT/Nj84Pzr/Pr8Df0j/Tz9Wf16/Z39xP3u/Rv+Sv58/rD+5f4d/1X/j//J/wIA"
            + "PQB3ALAA6AAfAVQBiAG5AecBEwI9AmMChgKlAsIC2gLwAgEDEAMaAyIDJgMmAyQDHgMVAwkD+wLq"
            + "AtYCwAKoAo0CcQJTAjMCEQLuAcoBpAF+AVYBLQEEAdoAsACFAFkALgACANj/rP+B/1b/LP8C/9n+"
            + "sP6J/mL+Pf4Z/vb91f21/Zf9e/1g/Uj9Mv0f/Q79AP30/Ov85vzj/OP85/zu/Pn8B/0Y/S39Rv1h"
            + "/YD9o/3I/fD9G/5J/nn+rP7g/hX/TP+E/73/9v8uAGcAnwDWAAwBQQF0AaQB0gH+AScCTQJwApAC"
            + "rALFAtsC7QL8AggDEAMUAxYDFAMPAwcD/QLvAt8CzQK4AqAChwJsAk8CMAIPAu0BygGlAX8BWQEx"
            + "AQkB4AC2AIwAYgA3AAwA4v+4/43/Y/85/xD/5/6//pj+cv5N/ir+B/7m/cf9qf2N/XP9W/1F/TH9"
            + "IP0S/Qb9/fz3/PP88/z2/P38B/0U/ST9OP1P/Wn9h/2o/cz98/0c/kn+d/6o/tr+D/9E/3v/sv/q"
            + "/yAAWACPAMUA+gAuAWABkAG+AekBEgI4AlsCewKXArECxwLaAukC9QL+AgMDBgMFAwED+gLwAuQC"
            + "1QLDAq8CmQKBAmYCSgIsAg0C7AHJAaYBgQFbATQBDQHlALwAkwBpAD8AFQDs/8L/mf9v/0b/Hf/1"
            + "/s7+qP6C/l7+Ov4Y/vf92P27/Z/9hf1t/Vf9RP0y/ST9F/0O/Qf9BP0D/Qb9C/0U/SD9MP1C/Vj9"
            + "cv2O/a790P32/R7+SP51/qX+1v4I/zz/cv+n/97/EwBKAIAAtQDpABwBTQF9AaoB1QH9ASMCRgJm"
            + "AoMCnQKzAsYC1gLjAuwC8gL1AvUC8gLsAuQC2ALKArkCpgKRAnoCYQJFAikCCgLqAckBpgGCAV0B"
            + "OAERAeoAwgCZAHEASAAeAPb/zf+k/3v/U/8r/wP/3P62/pH+bf5K/in+CP7p/cz9sP2X/X/9af1V"
            + "/UT9Nf0p/R/9GP0U/RP9FP0Z/SH9Lf07/U39Yv16/ZX9s/3V/fn9H/5J/nT+ov7R/gP/Nf9p/53/"
            + "0v8HADwAcQClANgACgE7AWoBlgHBAekBDwIyAlICbwKJAp8CswLEAtEC2wLiAuYC5gLkAt8C1wLM"
            + "Ar8CsAKeAokCcwJbAkECJQIHAugByAGmAYMBXwE6ARUB7gDHAKAAeABQACcAAADX/6//h/9f/zf/"
            + "EP/q/sX+oP59/lr+Of4Z/vr93f3C/aj9kP16/Wf9Vf1G/Tr9MP0o/ST9Iv0j/Sf9L/05/Uf9V/1r"
            + "/YL9nP25/dn9/P0h/kn+c/6f/s3+/f4u/2H/lP/I//z/LwBjAJYAyAD5ACkBVwGEAa4B1gH7AR4C"
            + "PgJbAnUCjAKgArECvwLKAtEC1gLXAtYC0QLKAsECtQKmApUCggJsAlUCPAIhAgQC5gHHAaYBhAFh"
            + "AT0BGAHzAMwApgB/AFcALwAIAOH/uf+S/2v/RP8d//j+0/6v/oz+av5J/in+C/7u/dL9uf2h/Yv9"
            + "eP1m/Vf9Sv1A/Tj9M/0x/TL9Nf08/UX9Uv1i/XX9i/2j/b/93v3//SP+Sv5y/p3+yv74/ij/Wf+L"
            + "/73/8P8iAFUAhwC5AOkAGAFGAXEBmwHDAegBCgIqAkgCYgJ5Ao4CnwKtArkCwQLGAsgCyALEAr4C"
            + "tQKqApwCjAJ6AmUCTwI3Ah0CAQLkAcUBpQGEAWIBPwEbAfcA0QCrAIUAXgA3ABAA6v/D/5z/dv9Q"
            + "/yr/Bf/h/r3+mv55/lj+Of4b/v794/3K/bL9nP2J/Xf9aP1b/VD9SP1D/UD9QP1D/Un9Uv1e/Wz9"
            + "fv2T/av9xf3j/QP+Jv5L/nL+m/7H/vT+Iv9S/4L/tP/l/xYASAB5AKkA2QAHATQBXwGJAbAB1QH4"
            + "ARcCNQJPAmcCfAKNApwCqAKxArYCuQK5ArcCsQKqAp8CkgKDAnICXgJJAjECGAL+AeEBxAGlAYUB"
            + "YwFBAR4B+gDWALEAiwBlAD8AGQDz/83/p/+B/1v/Nv8S/+7+y/6p/of+Z/5I/ir+Dv7z/dr9wv2t"
            + "/Zn9h/14/Wv9YP1Y/VL9T/1O/VH9Vv1e/Wn9d/2I/Zv9sv3M/ej9B/4o/kz+cv6a/sT+8P4d/0v/"
            + "ev+q/9v/CwA7AGsAmwDKAPcAJAFOAXcBngHDAeUBBQIiAj0CVQJqAnwCiwKXAqACpwKrAqsCqgKl"
            + "Ap4ClAKIAnoCagJXAkICLAIUAvoB3wHCAaQBhQFkAUMBIQH+ANoAtgCRAGwARgAhAPz/1/+x/4z/"
            + "Z/9C/x7/+/7Y/rb+lv52/lf+Ov4d/gP+6v3S/b39qf2X/Yj9ev1v/Wf9Yf1d/Vz9Xv1i/Wr9dP2B"
            + "/ZH9pP25/dL97f0L/iv+Tf5y/pn+wv7s/hj/Rf9z/6L/0f8AAC8AXgCNALsA6AATAT0BZgGMAbEB"
            + "0wHzARACKwJDAlgCagJ6AocCkQKYApwCngKcApkCkgKKAn4CcQJhAlACPAInAg8C9gHcAcABowGF"
            + "AWUBRQEjAQEB3gC7AJcAcgBOACkABADg/7v/lv9y/07/Kv8I/+X+xP6k/oT+Zv5J/i3+Ev75/eL9"
            + "zf25/af9mP2K/X/9dv1v/Wv9av1r/W/9dv1//Yv9mv2s/cH92P3y/Q/+Lv5P/nP+mP7A/un+E/8/"
            + "/2z/mf/I//b/IwBSAH8ArQDZAAQBLQFVAXsBnwHBAeEB/gEZAjECRwJZAmkCdwKBAokCjgKQAo8C"
            + "jAKHAn8CdAJoAlkCSAI2AiECCwLzAdkBvgGiAYQBZgFGASUBBAHiAL8AnAB4AFQAMAAMAOn/xP+g"
            + "/33/Wf82/xT/8v7R/rH+kv50/lf+PP4h/gn+8v3c/cj9t/2n/Zn9jv2F/X79ef13/Xj9e/2B/Yr9"
            + "lv2k/bX9yP3f/fj9E/4x/lH+c/6Y/r7+5v4P/zn/Zf+R/77/7P8YAEYAcgCfAMoA9AAdAUUBagGO"
            + "AbAB0AHtAQgCIAI2AkkCWQJnAnICegJ/AoICggKAAnsCdAJqAl8CUQJBAi8CGwIGAu8B1gG8AaAB"
            + "hAFmAUcBJwEHAeUAwwChAH4AWwA3ABQA8f/O/6r/h/9k/0L/IP///t7+vv6g/oL+Zf5K/jD+GP4B"
            + "/uv92P3G/bb9qP2d/ZP9jP2H/YX9hf2I/Y39lf2g/a39vf3Q/eX9/f0X/jT+U/50/pf+vP7j/gv/"
            + "NP9f/4r/tv/i/w4AOgBmAJEAvADmAA4BNQFaAX4BnwG/AdwB9wEPAiUCOAJJAlcCYgJrAnECdAJ1"
            + "AnQCcAJpAmACVgJIAjkCKAIVAgEC6gHTAbkBnwGDAWYBSAEpAQkB6QDHAKYAhABhAD4AGwD5/9b/"
            + "tP+R/2//Tf8r/wv/6/7L/q3+kP5z/lj+P/4m/g/++v3n/dX9xf23/av9of2a/ZX9kv2S/ZT9mf2g"
            + "/ar9t/3G/dj97P0D/hz+OP5V/nX+l/67/uD+B/8w/1n/g/+u/9n/AwAvAFoAhQCuANcA/wAmAUoB"
            + "bgGPAa4BywHmAf8BFQIoAjkCRwJTAlwCYwJnAmkCaAJkAl4CVwJMAkACMgIhAg8C/AHmAc8BtwGd"
            + "AYIBZgFJASoBCwHsAMsAqgCJAGcARQAjAAAA3/+9/5v/ef9Y/zf/Fv/3/tj+uv6d/oH+Zv5N/jX+"
            + "Hv4J/vX94/3T/cX9uf2v/aj9ov2f/Z79oP2k/av9tP3A/c793/3z/Qj+If47/lj+d/6X/rr+3v4E"
            + "/yv/U/98/6b/0P/7/yQATgB4AKEAygDxABcBOwFeAX8BngG7AdYB7gEEAhgCKQI4AkQCTgJVAloC"
            + "XAJbAlkCVAJNAkMCOAIqAhsCCQL2AeIBzAG0AZsBgQFlAUkBLAENAe4AzwCuAI4AbQBLACoACADn"
            + "/8b/pP+D/2L/Qv8i/wP/5P7H/qr+jv50/lv+Q/4s/hf+A/7y/eL91P3H/b39tf2v/az9q/2s/a/9"
            + "tv2+/cn91/3n/fn9Dv4l/j/+Wv54/pj+uf7d/gH/J/9O/3b/n//I//H/GgBDAGwAlQC8AOMACAEs"
            + "AU8BbwGOAasBxgHeAfUBCQIaAikCNgJAAkcCTAJPAk8CTQJJAkMCOgIvAiICFAIDAvEB3QHIAbEB"
            + "mQF/AWUBSQEtAQ8B8QDSALIAkgByAFEAMAAPAO//zv+t/43/bP9M/y3/Dv/w/tP+t/6b/oH+aP5Q"
            + "/jr+Jf4R/gD+8P3h/dX9y/3D/bz9uf23/bj9u/3A/cj90v3f/e79AP4U/ir+Q/5d/nr+mf65/tv+"
            + "//4j/0n/cP+Y/8D/6f8QADkAYQCIAK8A1QD6AB4BQAFgAX8BnAG2Ac8B5QH5AQsCGgInAjICOgI/"
            + "AkMCRAJCAj8COQIxAicCGwINAv0B7AHZAcQBrgGXAX4BZAFJAS0BEQHzANUAtgCXAHcAVwA3ABYA"
            + "9//W/7b/lv92/1f/OP8a//z+3/7D/qj+jv51/l7+R/4z/h/+Df79/e/94/3Y/dD9yf3F/cP9w/3G"
            + "/cv90v3c/ej99v0H/hr+L/5H/mD+fP6Z/rn+2v78/iD/Rf9r/5H/uP/g/wcALgBWAH0AowDIAO0A"
            + "EAExAVEBcAGMAacBwAHWAeoB/AEMAhkCJAIsAjICNgI4AjcCNAIvAicCHgITAgYC9wHmAdQBwAGr"
            + "AZQBfAFjAUkBLgESAfUA2AC6AJsAfABdAD0AHQD+/97/v/+f/4D/Yf9D/yX/B//r/s/+tf6b/oL+"
            + "a/5V/kD+Lf4b/gv+/P3w/eX93f3W/dH9z/3P/dH91f3c/eX98P3+/Q7+IP40/kv+Y/5+/pv+uf7Z"
            + "/vr+Hf9B/2b/i/+x/9j///8lAEsAcQCXALwA3wACASMBQwFhAX4BmAGxAccB2wHuAf0BCwIWAh8C"
            + "JgIqAiwCLAIpAiUCHgIWAgsC/wHwAeEBzwG8AacBkgF7AWIBSQEvARMB9wDaAL0AnwCBAGIAQwAk"
            + "AAQA5v/H/6j/if9r/03/L/8T//b+2/7B/qf+j/54/mL+Tf46/ij+GP4K/v398v3p/eL93f3b/dr9"
            + "2/3f/eX97v34/QX+FP4m/jn+T/5n/oD+nP65/tj++P4a/z3/Yf+F/6v/0P/2/xsAQQBmAIsArwDT"
            + "APUAFgE1AVMBbwGKAaIBuQHNAd8B7wH9AQkCEgIZAh4CIAIhAh8CGwIVAg0CAwL4AeoB2wHKAbgB"
            + "pAGPAXkBYQFIAS8BFAH5AN0AwACjAIUAZwBJACoACwDu/8//sf+S/3T/V/86/x3/Av/n/s3+s/6b"
            + "/oT+bv5a/kf+Nf4l/hf+Cv7//fb97v3p/eb95f3m/en97/33/QH+Df4b/iz+Pv5T/mr+g/6d/rr+"
            + "1/73/hf/Of9c/4D/pP/J/+7/EgA3AFwAgACkAMYA6AAIAScBRQFhAXsBlAGqAb8B0QHhAfAB+wEF"
            + "Ag0CEgIVAhYCFQIRAgwCBQL7AfAB5AHVAcUBswGgAYwBdgFgAUgBLwEVAfoA3wDDAKYAiQBsAE4A"
            + "MAASAPX/1/+5/5v/fv9h/0T/KP8N//L+2P6//qf+kf57/mb+U/5C/jL+I/4W/gv+Av76/fX98v3w"
            + "/fH99P34/QD+Cf4U/iL+Mv5E/lj+bf6F/p/+uv7X/vb+Ff82/1j/e/+e/8L/5v8JAC4AUgB1AJgA"
            + "ugDbAPsAGgE4AVMBbQGGAZwBsQHDAdQB4gHuAfgBAAIGAgkCCwIKAgcCAwL8AfQB6QHdAc8BwAGv"
            + "AZ0BiQF0AV4BRwEvARYB/ADhAMYAqgCNAHAAUwA2ABgA/P/e/8H/pP+H/2r/Tv8y/xf//f7j/sv+"
            + "s/6d/of+c/5g/k7+Pv4w/iP+F/4O/gb+Af79/fv9+/39/QL+CP4R/hz+Kf44/kn+XP5x/oj+of67"
            + "/tf+9P4T/zP/VP92/5j/u//f/wEAJQBIAGsAjQCvAM8A7wANASoBRgFgAXgBjwGjAbYBxgHVAeEB"
            + "7AH0AfoB/gEAAgAC/gH6AfQB7AHiAdcByQG7AasBmQGGAXIBXAFGAS4BFgH9AOMAyACtAJEAdQBY"
            + "ADsAHwABAOX/yf+s/4//c/9X/zz/Iv8I/+7+1v6//qj+k/5//mz+Wv5K/jz+L/4j/hr+Ev4M/gj+"
            + "Bv4F/gf+C/4R/hn+I/4w/j7+Tv5h/nX+i/6j/rz+1/70/hH/MP9Q/3H/k/+1/9f/+v8cAD4AYQCC"
            + "AKMAxADjAAEBHgE5AVMBawGBAZYBqQG5AcgB1QHfAegB7wHzAfUB9gH0AfEB6wHkAdsB0AHEAbYB"
            + "pgGVAYMBbwFbAUUBLgEWAf4A5ADKALAAlQB5AF0AQQAkAAgA7P/Q/7T/mP98/2H/Rv8s/xL/+f7h"
            + "/sr+tP6f/ov+eP5m/lb+SP47/i/+Jf4d/hf+E/4Q/hD+Ef4V/hr+If4r/jf+RP5U/mX+ef6O/qX+"
            + "vf7X/vP+EP8u/03/bf+O/6//0f/z/xQANQBXAHgAmQC4ANcA9QARASwBRgFeAXQBiQGcAawBuwHI"
            + "AdMB3AHjAegB6wHsAeoB5wHjAdwB0wHJAb4BsAGhAZEBgAFtAVkBRAEtARYB/gDmAMwAsgCYAH0A"
            + "YQBGACoADgDz/9f/u/+g/4X/av9P/zX/HP8E/+z+1f6//qr+lv6E/nL+Yv5U/kb+O/4x/in+Iv4e"
            + "/hv+Gv4b/h7+I/4q/jL+Pf5K/ln+av58/pH+p/6//tj+8/4P/yz/Sv9p/4n/qf/K/+v/DAAtAE4A"
            + "bgCOAK0AzADpAAUBIAE5AVEBZwF8AY8BoAGvAbwBxwHQAdgB3QHgAeIB4QHeAdoB1AHMAcMBuAGr"
            + "AZ0BjQF8AWoBVwFCAS0BFgH/AOcAzgC1AJsAgQBmAEsALwAUAPr/3v/D/6j/jf9z/1j/P/8m/w7/"
            + "9v7g/sr+tf6h/o/+fv5u/l/+Uv5G/jz+NP4t/ij+Jf4k/iT+J/4r/jL+Ov5E/lD+X/5v/oD+lP6p"
            + "/sD+2f7y/g7/Kv9H/2X/hP+k/8T/5P8EACQARQBlAIQAowDAAN0A+QAUAS0BRQFbAW8BggGTAaMB"
            + "sAG7AcUBzAHSAdYB2AHXAdYB0gHMAcUBvAGyAaUBmAGJAXkBZwFVAUEBLAEWAf8A6ADQALcAngCE"
            + "AGoATwA1ABoAAADl/8r/sP+V/3v/Yf9I/zD/GP8A/+r+1f7A/qz+mv6J/nn+av5d/lH+R/4//jj+"
            + "M/4v/i3+Lv4w/jT+Ov5B/kv+V/5k/nP+hP6X/qz+wv7Z/vL+Df8o/0X/Yv+A/5//vv/e//7/HAA8"
            + "AFsAegCYALYA0gDuAAgBIQE5AU8BYwF2AYcBlwGkAbABugHBAccBzAHOAc4BzQHJAcQBvgG1AasB"
            + "oAGTAYUBdQFkAVIBPwErARYBAAHpANEAuQChAIcAbgBUADoAHwAFAOv/0f+3/53/g/9q/1H/Of8h"
            + "/wr/9P7f/sv+t/6l/pT+hP51/mj+XP5S/kn+Qv49/jn+N/43/jn+PP5B/kn+Uv5d/mr+eP6J/pv+"
            + "rv7E/tr+8/4M/yf/Qv9f/3z/mv+5/9j/9/8VADQAUgBxAI4AqwDHAOIA/AAVAS0BQwFXAWoBewGL"
            + "AZgBpAGuAbYBvQHBAcQBxQHEAcEBvQG2Aa8BpQGaAY4BgAFxAWEBUAE9ASoBFQEAAeoA0wC7AKMA"
            + "igBxAFgAPgAlAAsA8v/Y/77/pf+L/3L/Wv9C/yv/FP/+/un+1f7C/rD+n/6P/oD+c/5n/l3+VP5N"
            + "/kf+Q/5B/kD+Qf5E/kn+UP5Z/mP+b/59/o3+nv6x/sb+2/7z/gv/Jf9A/1z/eP+W/7P/0v/w/w0A"
            + "LABKAGcAhQChAL0A2ADxAAoBIQE3AUsBXgFvAX8BjQGZAaMBrAGyAbcBugG8AbsBuQG1Aa8BqAGf"
            + "AZUBiQF8AW4BXgFNATsBKAEVAQAB6gDUAL0ApQCNAHUAXABDACoAEAD4/97/xf+s/5P/e/9j/0v/"
            + "NP8e/wj/8/7f/sz+uv6p/pn+i/5+/nL+Z/5e/lf+Uf5N/kr+Sf5K/k3+Uf5X/l/+af51/oL+kf6i"
            + "/rT+yP7d/vP+C/8k/z7/Wf91/5H/rv/M/+r/BgAkAEEAXwB7AJcAswDNAOcA/wAWASwBQAFTAWQB"
            + "dAGCAY4BmAGhAagBrQGxAbIBsgGwAa0BqAGhAZkBjwGEAXgBagFbAUsBOQEnARQBAAHrANUAvgCo"
            + "AJAAeABgAEcALwAWAP7/5f/M/7P/m/+D/2v/VP89/yf/Ef/9/un+1v7E/rT+pP6V/oj+fP5y/mj+"
            + "Yf5b/lb+U/5S/lP+Vf5Z/l/+Zv5v/nr+h/6V/qX+t/7K/t7+9P4L/yP/Pf9X/3L/jv+q/8b/4/8A"
            + "AB0AOQBWAHIAjgCpAMMA3AD0AAsBIAE1AUcBWQFoAXcBgwGOAZcBngGjAacBqQGqAagBpQGhAZsB"
            + "kwGKAX8BcwFmAVgBSAE3ASYBEwH/AOsA1gDAAKoAkwB7AGMASwAzABsAAgDr/9L/uv+i/4r/c/9c"
            + "/0b/MP8b/wb/8/7g/s7+vv6u/p/+kv6G/nz+cv5r/mT+YP5d/lv+W/5d/mH+Zv5t/nX+gP6M/pr+"
            + "qf66/sz+4P71/gv/I/87/1X/b/+K/6X/wf/e//r/FQAyAE4AagCFAJ8AuQDSAOoAAAEWASoBPAFO"
            + "AV0BbAF4AYMBjAGUAZoBngGgAaEBoAGeAZoBlAGNAYQBegFvAWIBVAFFATUBJAESAf8A6wDWAMEA"
            + "qwCVAH4AZwBPADgAIAAIAPH/2f/B/6n/kv97/2T/Tv85/yT/EP/8/ur+2P7H/rj+qv6c/pD+hv58"
            + "/nT+bv5p/mb+ZP5k/mX+aP5t/nP+fP6F/pH+nv6t/r3+zv7h/vb+C/8i/zr/Uv9s/4b/of+8/9j/"
            + "9P8PACoARgBhAHwAlgCvAMgA3wD2AAsBHwEyAUMBUwFhAW4BeQGCAYoBkAGVAZcBmQGYAZYBkgGN"
            + "AYcBfgF1AWoBXgFRAUIBMwEiAREB/gDrANcAwgCtAJcAgQBqAFMAPAAkAA0A9v/f/8f/sP+Z/4L/"
            + "bP9W/0H/Lf8Z/wX/8/7i/tH+wv6z/qb+mv6P/ob+fv53/nL+bv5s/mz+bf5w/nT+ev6C/ov+lv6i"
            + "/rD+wP7R/uP+9/4M/yL/Of9R/2n/g/+d/7j/0//u/wgAIwA+AFkAcwCNAKYAvgDVAOwAAQEVAScB"
            + "OAFIAVcBYwFvAXgBgAGHAYsBjwGQAZABjgGLAYcBgAF5AXABZgFaAU0BPwEwASABDwH9AOsA1wDD"
            + "AK4AmQCDAG0AVwBAACkAEgD8/+X/zv+3/6D/iv90/1//Sv81/yH/D//8/uv+2/7L/r3+sP6k/pn+"
            + "j/6H/oD+e/53/nX+dP51/nf+e/6B/oj+kf6b/qf+tP7D/tP+5f74/gz/If84/0//Z/+A/5n/s//O"
            + "/+j/AgAdADcAUQBrAIQAnQC1AMwA4gD3AAoBHQEuAT4BTAFZAWUBbgF3AX0BggGGAYgBiAGHAYQB"
            + "gAF6AXMBawFhAVYBSgE8AS4BHgEOAf0A6wDYAMQAsACbAIYAcABaAEQALQAXAAAA6v/U/73/p/+R"
            + "/3z/Zv9S/z7/Kv8X/wX/9P7k/tX+xv65/q3+ov6Z/pD+if6E/oD+ff58/n3+f/6C/of+jv6W/qD+"
            + "q/64/sb+1v7n/vn+Df8h/zf/Tv9l/33/lv+v/8n/4//9/xYAMABKAGMAfACUAKwAwgDYAO0AAAET"
            + "ASQBNAFCAU8BWwFlAW0BdAF5AX0BfwGAAX8BfQF5AXQBbQFlAVwBUgFGATkBKwEcAQwB/ADqANgA"
            + "xQCxAJ0AiABzAF0ASAAxABsABQDw/9r/xP+u/5j/g/9u/1r/Rv8y/yD/Dv/9/u3+3v7Q/sL+tv6r"
            + "/qL+mf6S/o3+iP6F/oT+hP6G/on+jv6U/pz+pf6w/rz+yv7Z/un++/4N/yH/Nv9M/2P/e/+T/6v/"
            + "xP/e//f/EAApAEIAWwB0AIwAowC5AM8A4wD3AAkBGgEqATgBRQFRAVsBZAFrAXEBdQF3AXgBeAF2"
            + "AXMBbgFoAWABVwFNAUIBNgEpARoBCwH7AOoA2ADFALIAngCKAHUAYABLADUAIAAKAPX/3//K/7T/"
            + "n/+K/3X/Yf9O/zv/KP8X/wb/9v7n/tn+y/6//rT+q/6i/pv+lf6R/o7+jP6M/o3+kP6U/pr+of6q"
            + "/rT+wP7N/tv+6/78/g7/Iv82/0v/Yf94/5D/qP/A/9n/8v8KACMAOwBUAGwAgwCaALAAxgDaAO0A"
            + "/wAQASABLwE8AUcBUgFbAWIBaAFsAW8BcQFwAW8BbAFoAWIBWwFTAUkBPwEzASYBGAEJAfkA6QDY"
            + "AMYAswCgAIwAeABjAE4AOQAkAA8A+v/l/8//uv+l/5H/ff9p/1X/Q/8x/x//Dv/+/u/+4f7U/sj+"
            + "vf60/qv+pP6e/pn+lv6U/pP+lP6X/pv+oP6n/q/+uf7E/tD+3v7t/v7+D/8i/zb/Sv9g/3b/jf+k"
            + "/7z/1P/t/wQAHAA1AE0AZAB7AJIAqAC9ANEA5AD2AAcBFwElATIBPgFJAVIBWQFfAWQBZwFpAWkB"
            + "aAFlAWIBXAFWAU4BRQE7AS8BIwEWAQcB+ADoANcAxgC0AKEAjgB6AGYAUgA9ACgAEwD//+r/1f/A"
            + "/6z/mP+E/3D/Xf9K/zn/J/8X/wf/+P7q/t3+0f7G/rz+tP6s/qb+of6e/pv+m/6b/p3+of6m/qz+"
            + "tP69/sj+1P7h/vD+AP8Q/yP/Nv9K/17/dP+K/6H/uP/Q/+j///8WAC4ARgBdAHQAigCfALQAyADb"
            + "AO0A/gANARwBKQE1AUABSQFQAVcBXAFfAWEBYgFhAV8BWwFXAVEBSQFBATcBLAEgARMBBgH3AOcA"
            + "1wDGALQAogCPAHwAaABVAEAALAAXAAMA7//b/8b/sv+e/4r/d/9k/1L/QP8v/x//D/8A//P+5v7a"
            + "/s/+xf68/rT+rv6p/qX+o/6i/qL+pP6n/qz+sv65/sL+zP7X/uT+8v4B/xL/I/82/0n/Xf9y/4j/"
            + "nv+1/8z/4//6/xEAKAA/AFYAbACCAJcArAC/ANIA5AD1AAQBEwEgASwBNwFAAUgBTgFUAVcBWgFb"
            + "AVoBWAFVAVEBSwFEATwBMwEpAR0BEQEEAfUA5gDXAMYAtQCjAJEAfgBrAFcARAAwABwABwD0/+D/"
            + "zP+4/6T/kf9+/2v/Wf9I/zf/J/8X/wn/+/7u/uL+1/7N/sT+vf62/rH+rf6q/qn+qf6r/q3+sv63"
            + "/r7+xv7Q/tv+5/71/gP/E/8k/zb/SP9c/3D/hf+b/7H/yP/e//X/CwAiADgATwBlAHoAjwCjALcA"
            + "yQDbAOwA+wAKARcBIwEuATcBPwFGAUwBUAFSAVMBUwFSAU8BSwFGAUABOAEvASUBGgEOAQIB9ADl"
            + "ANYAxgC1AKQAkgCAAG0AWgBHADMAHwAMAPn/5f/R/77/qv+X/4X/cv9h/0//P/8v/x//Ef8D//b+"
            + "6v7f/tX+zP7F/r7+uf61/rL+sP6w/rH+tP63/r3+w/7L/tT+3/7q/vf+Bf8U/yX/Nv9I/1v/b/+D"
            + "/5j/rv/E/9r/8P8GABwAMgBIAF4AcwCIAJsArwDBANMA4wDzAAEBDgEaASUBLwE3AT4BRAFIAUsB"
            + "TAFNAUwBSQFGAUEBOwEzASsBIgEXAQwB/wDyAOQA1QDGALUApQCTAIEAbwBdAEoANwAjABAA/f/q"
            + "/9f/w/+w/57/i/95/2j/V/9G/zb/J/8Y/wv//v7y/uf+3f7U/s3+xv7A/rz+uf63/rf+uP66/r3+"
            + "wv7I/tD+2P7i/u3++v4H/xb/Jv82/0j/Wv9u/4H/lv+r/8D/1v/s/wAAFgAsAEIAVwBsAIAAlACn"
            + "ALkAygDbAOoA+QAGARIBHQEnAS8BNgE8AUABRAFFAUYBRQFDAUABPAE2AS8BJwEeARQBCQH9APEA"
            + "4wDVAMUAtgClAJQAgwBxAF8ATQA6ACcAFAABAO//3P/J/7b/pP+S/4D/bv9e/03/Pv8u/yD/E/8G"
            + "//r+7/7l/tz+1P7O/sj+xP7A/r7+vv6+/sD+w/7H/s3+1P7c/ub+8P78/gn/GP8n/zf/SP9a/2z/"
            + "gP+U/6j/vf/S/+f//f8RACYAPABQAGUAeQCMAJ8AsQDCANMA4gDwAP4ACgEVAR4BJwEuATQBOQE8"
            + "AT4BPwE/AT0BOgE2ATEBKwEjARsBEQEHAfsA7wDiANQAxQC2AKYAlQCEAHMAYQBPAD0AKgAYAAUA"
            + "8//h/87/vP+q/5j/hv91/2T/VP9F/zb/KP8a/w7/Av/3/u3+5P7c/tX+z/7L/sf+xf7E/sT+xv7J"
            + "/s3+0v7Z/uD+6f70/v/+DP8Z/yj/N/9I/1n/a/9+/5H/pf+6/87/4//4/wwAIQA2AEoAXgByAIUA"
            + "mACpALoAywDaAOgA9QABAQwBFgEfASYBLQExATUBOAE5ATkBNwE1ATEBLAEmAR8BFwEOAQQB+QDt"
            + "AOAA0wDEALYApgCWAIYAdQBjAFIAQAAuABsACQD4/+X/0//B/6//nv+M/3z/a/9b/0z/Pf8v/yL/"
            + "Ff8J//7+9P7r/uP+3P7X/tL+zv7M/sv+y/7M/s7+0v7X/t3+5f7t/vf+Av8O/xv/Kf84/0j/Wf9q"
            + "/33/j/+j/7b/y//f//P/BwAbADAARABYAGsAfgCQAKIAswDDANIA4ADtAPkABQEOARcBHwElASoB"
            + "LgExATIBMgExAS8BLAEnASIBGwETAQsBAQH2AOsA3wDSAMQAtQCmAJcAhwB2AGUAVABDADEAHwAN"
            + "APz/6v/Y/8b/tf+j/5L/gv9y/2L/U/9E/zb/Kf8c/xH/Bv/8/vP+6/7k/t7+2f7V/tP+0f7R/tL+"
            + "1P7X/tz+4v7p/vH++v4F/xD/Hf8q/zn/SP9Z/2r/e/+O/6D/tP/H/9v/7/8CABYAKgA+AFEAZQB3"
            + "AIkAmwCrALsAygDYAOYA8gD9AAcBEAEXAR4BIwEnASoBLAEsASwBKgEnASMBHQEXARABBwH+APQA"
            + "6QDdANEAwwC1AKcAlwCIAHgAZwBWAEUANAAiABEAAADu/93/y/+6/6n/mP+I/3j/aP9Z/0v/Pf8w"
            + "/yT/GP8N/wP/+v7y/uv+5f7g/tz+2f7X/tf+2P7Z/t3+4f7m/u3+9f79/gf/E/8f/yz/Ov9J/1j/"
            + "af96/4z/nv+x/8T/1//r////EQAlADgASwBeAHEAggCTAKQAtADDANEA3gDqAPUA/wAIARABFgEc"
            + "ASABIwElASYBJgEkASIBHgEZARMBDAEEAfsA8gDnANsAzwDCALUApwCYAIkAeQBpAFgASAA3ACYA"
            + "FAADAPP/4f/Q/7//r/+e/47/fv9v/2D/Uv9E/zf/K/8f/xT/Cv8B//n+8v7s/uf+4/7g/t7+3f7d"
            + "/t/+4v7m/uv+8f74/gH/Cv8V/yH/Lf87/0n/WP9o/3n/iv+c/67/wf/U/+f/+v8NACAAMwBGAFgA"
            + "agB8AI0AnQCtALsAyQDWAOIA7gD4AAEBCQEPARUBGgEdAR8BIAEgAR8BHAEZARQBDwEIAQEB+ADv"
            + "AOUA2gDOAMIAtACnAJgAiQB6AGoAWgBKADkAKQAYAAcA9//m/9X/xP+0/6T/lP+E/3X/Zv9Y/0v/"
            + "Pv8x/yb/G/8R/wj/AP/5/vP+7f7p/ub+5P7j/uP+5P7n/ur+7/71/vz+BP8N/xf/I/8v/zz/Sv9Z"
            + "/2j/eP+J/5r/rP++/9H/4//2/wgAGwAuAEAAUgBkAHUAhgCWAKUAtADCAM8A2wDmAPAA+QABAQgB"
            + "DgETARYBGQEaARoBGQEXARQBEAELAQUB/QD1AOwA4wDYAM0AwQC0AKYAmQCKAHsAbABcAEwAPAAs"
            + "ABsACgD7/+r/2v/J/7n/qf+Z/4r/e/9t/1//Uf9E/zj/Lf8i/xj/D/8H/wD/+f70/vD+7P7q/un+"
            + "6f7q/uz+7/70/vn+AP8H/xD/Gv8l/zD/Pf9K/1n/aP93/4j/mf+q/7z/zv/g//L/BAAWACgAOwBM"
            + "AF4AbwB/AI8AnwCtALsAyADUAN8A6QDyAPoAAQEHAQwBEAETARQBFQEUARIBDwEMAQcBAQH6APIA"
            + "6gDgANYAywDAALMApgCZAIsAfABtAF4ATgA/AC4AHgAOAP//7v/e/87/vv+u/5//kP+B/3P/Zf9X"
            + "/0v/P/8z/yn/H/8W/w7/Bv8A//r+9v7y/vD+7/7u/u/+8f70/vj+/f4D/wv/E/8c/yf/Mv8+/0v/"
            + "Wf9o/3f/h/+X/6j/uf/L/9z/7v8AABIAIwA1AEcAWABpAHkAiQCYAKYAtADBAM0A2ADiAOsA8wD7"
            + "AAEBBgEKAQwBDgEPAQ8BDQELAQcBAwH9APcA7wDnAN4A1ADKAL4AswCmAJkAiwB9AG4AYABQAEEA"
            + "MQAhABEAAQDy/+L/0v/D/7P/pP+V/4f/eP9r/17/Uf9F/zr/L/8l/xz/FP8N/wb/Af/8/vn+9v70"
            + "/vT+9P72/vn+/f4B/wf/Dv8W/x//Kf80/z//TP9Z/2f/dv+G/5b/pv+3/8j/2f/r//z/DQAfADAA"
            + "QQBSAGMAcwCCAJEAoACtALoAxgDRANsA5ADtAPQA+gD/AAMBBgEIAQkBCQEIAQYBAwH+APkA8wDs"
            + "AOQA3ADSAMgAvQCyAKYAmQCMAH4AcABhAFIAQwA0ACQAFQAFAPb/5v/X/8f/uP+p/5v/jP9+/3H/"
            + "ZP9X/0v/QP82/yz/I/8b/xP/Df8H/wL///78/vr++f76/vv+/f4B/wX/C/8S/xn/Iv8r/zb/Qf9N"
            + "/1r/Z/92/4X/lP+k/7X/xf/W/+f/+f8JABoAKwA8AE0AXQBtAHwAiwCZAKcAswC/AMoA1ADeAOYA"
            + "7QD0APkA/QABAQMBBAEEAQMBAQH+APoA9gDwAOkA4gDZANAAxwC8ALEApQCZAIwAfgBxAGIAVABF"
            + "ADYAJwAYAAgA+v/q/9v/zP+9/67/oP+S/4T/d/9q/13/Uv9G/zz/Mv8p/yH/Gf8T/w3/CP8E/wL/"
            + "AP///v/+AP8C/wX/Cv8P/xX/HP8k/y3/N/9C/07/Wv9o/3X/hP+T/6P/sv/D/9P/5P/1/wUAFgAn"
            + "ADcASABYAGcAdgCFAJMAoACtALkAxADOANcA3wDnAO0A8wD3APsA/QD+AP8A/gD8APoA9gDyAOwA"
            + "5gDfANcAzgDFALsAsAClAJkAjAB/AHIAZABWAEcAOAAqABsADAD9/+7/3//Q/8L/s/+l/5f/if98"
            + "/2//Y/9Y/03/Qv84/y//J/8g/xn/E/8O/wr/B/8F/wT/BP8F/wf/Cv8O/xL/GP8f/yf/MP85/0T/"
            + "T/9b/2j/df+D/5L/of+x/8D/0f/h//H/AQASACIAMgBCAFIAYgBwAH8AjQCaAKYAsgC9AMcA0QDZ"
            + "AOEA5wDtAPEA9QD3APkA+gD5APgA9gDyAO4A6QDjANwA1QDMAMMAuQCvAKQAmACMAH8AcgBkAFcA"
            + "SAA6ACwAHQAOAAAA8v/k/9X/x/+5/6v/nv+R/4T/eP9t/2L/V/9N/0T/PP80/y3/J/8h/x3/Gf8W"
            + "/xT/E/8T/xT/Fv8Z/x3/If8n/y3/Nf89/0b/T/9a/2X/cf99/4r/mP+m/7T/wv/R/+D/7//+/w0A"
            + "GwAqADkARwBVAGMAcAB8AIgAkwCeAKcAsQC5AMAAxwDNANIA1gDZANsA3ADdANwA2wDZANYA0gDO"
            + "AMgAwgC8ALQArACkAJoAkQCHAHwAcQBmAFoATgBCADUAKQAcAA8AAwD3/+r/3v/R/8X/uf+u/6L/"
            + "l/+N/4P/ef9w/2f/X/9Y/1H/S/9F/0D/PP85/zf/Nf80/zT/NP82/zj/O/8//0T/Sf9P/1b/Xv9m"
            + "/2//eP+D/43/mP+k/7D/vP/I/9X/4v/v//z/CAAVACEALgA6AEYAUgBdAGgAcgB8AIUAjgCWAJ0A"
            + "owCpAK4AswC2ALkAuwC9AL0AvQC8ALoAuAC1ALEArQCoAKIAnACVAI4AhgB+AHUAbABjAFkATwBF"
            + "ADoAMAAlABoAEAAFAPv/8P/l/9v/0P/G/7z/s/+p/6D/l/+P/4f/gP95/3L/bf9n/2L/Xv9b/1j/"
            + "Vv9U/1P/U/9T/1T/Vv9Z/1z/YP9k/2n/b/91/3z/hP+M/5T/nf+m/7D/uv/E/8//2f/k/+//+v8E"
            + "AA8AGgAkAC8AOQBDAEwAVQBeAGYAbgB1AHwAggCIAI0AkQCVAJgAmwCdAJ4AngCeAJ4AnACbAJgA"
            + "lQCRAI0AiQCDAH4AeABxAGsAYwBcAFQATABEADsAMwAqACEAGAAPAAYA/v/1/+z/4//a/9L/yv/B"
            + "/7r/sv+r/6T/nf+X/5H/jP+H/4L/fv97/3j/df9z/3L/cf9x/3H/cv9z/3X/eP97/3//g/+H/4z/"
            + "kv+Y/5//pv+t/7T/vP/F/83/1v/e/+f/8P/5/wEACgATABwAJAAtADUAPQBEAEsAUgBZAF8AZABp"
            + "AG4AcgB2AHkAfAB+AH8AgACBAIEAgQCAAH4AfAB6AHcAdABwAGwAZwBiAF0AWABSAEwARgA/ADgA"
            + "MgArACMAHAAVAA4ABgAAAPn/8f/q/+P/3P/W/8//yf/D/73/t/+y/63/qP+k/6D/nP+Z/5b/k/+R"
            + "/5D/j/+O/47/jv+O/4//kf+T/5X/mP+b/5//o/+o/6z/sv+3/73/w//J/8//1v/d/+T/6//y//n/"
            + "AAAGAA0AFAAbACIAKAAuADQAOgA/AEQASQBOAFIAVQBZAFwAXgBgAGIAYwBkAGUAZQBlAGQAYwBh"
            + "AF8AXQBbAFgAVQBRAE0ASQBFAEEAPAA3ADIALQAnACIAHQAXABEADAAGAAAA/P/2//H/6//m/+H/"
            + "3P/X/9L/zv/J/8X/wf++/7r/t/+0/7L/sP+u/6z/q/+q/6n/qf+p/6r/q/+s/63/r/+x/7T/tv+5"
            + "/73/wP/E/8j/zf/R/9b/2//g/+X/6v/v//T/+v///wMACQAOABMAGAAcACEAJgAqAC4AMgA1ADgA"
            + "PAA+AEEAQwBFAEYASABJAEkASgBKAEkASQBIAEcARgBEAEIAQAA+ADsAOQA2ADMALwAsACgAJQAh"
            + "AB0AGQAVABEADQAJAAUAAQD+//r/9v/y/+7/6//n/+T/4P/d/9r/1//U/9L/0P/N/8v/yv/I/8f/"
            + "xv/F/8T/xP/E/8T/xP/F/8b/x//I/8n/y//N/8//0v/U/9f/2f/c/+D/4//m/+n/7f/w//T/+P/7"
            + "////AQAFAAgADAAPABIAFQAYABsAHgAgACIAJQAnACgAKgArAC0ALgAuAC8ALwAwADAALwAvAC4A"
            + "LgAtACwAKwApACgAJgAkACIAIAAeABwAGgAXABUAEwAQAA4ACwAJAAYABAABAAAA/f/7//j/9v/0"
            + "//L/8P/u/+z/6v/o/+f/5f/k/+L/4f/g/+D/3//e/97/3v/d/93/3f/e/97/3//f/+D/4f/i/+P/"
            + "5f/m/+f/6f/q/+z/7v/w//L/8//1//f/+f/7//3///8AAAIABAAFAAcACQAKAAwADQAPABAAEQAS"
            + "ABMAFAAVABUAFgAWABYAFwAXABcAFwAWABYAFgAVABUAFAATABMAEgARABAADwAOAA0ADAALAAoA"
            + "CQAIAAcABgAFAAMAAgABAAAAAAD///7//v/9//z/+//6//r/+f/4//j/9//3//f/9v/2//b/9v/2"
            + "//b/9v/2//b/9v/2//b/9//3//f/+P/4//j/+f/5//r/+v/7//v//P/8//3//f/+//7/////////"
            + "AAAAAAAAAAAAAAAAAAABAAEAAQABAAEAAQABAAEAAQAAAAAAAAAAAAAAAAA="
                if let data = Data(base64Encoded: b64) {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("wcar-tap-close.wav")
                    try? data.write(to: url)
                    AudioServicesCreateSystemSoundID(url as CFURL, &closeSoundID)
                }
            }
            if closeSoundID != 0 { AudioServicesPlaySystemSound(closeSoundID) }
        }
    }

    /// 指令对应的小组件钮 key（与视图 buttonKeys 一致）
    private static func buttonKey(_ control: ArcApi.Control) -> String? {
        switch control {
        case .lock: return "lock"
        case .ac: return "ac"
        case .trunk: return "trunk"
        case .find: return "find"
        case .window: return "window"
        default: return nil
        }
    }

    /// 控车保护 key/目标值（与 App 共用快照里的保护表）：
    /// 小组件下发后 App 刷新拿到云端旧值也不得打回旧状态
    private static func guardEntry(_ control: ArcApi.Control)
        -> (key: String, value: Bool)? {
        switch control {
        case .lock(let l): return ("lock", l)
        case .ac(let on, _): return ("ac", on)
        case .window(let o): return ("window", o)
        case .trunk(let o): return ("trunk", o)
        default: return nil
        }
    }

    /// 点锁前先拉云端最新锁状态（6 秒超时）。
    /// 以前快照上报超过 3 分钟就判「过期」，解锁一律改发锁车——
    /// 停着的车本来就长时间不上报，结果小组件连按几次全是锁车、
    /// 解不开，进一次 App 刷新上报时间后才恢复。拉不到返回 nil，
    /// 调用方不下发任何指令，绝不再拿旧快照乱发锁车。
    private static func fetchLatestLockState(vin: String)
        async -> (locked: Bool, reportedAt: Date?)? {
        let token = Keychain.get("tspToken")
        guard !token.isEmpty else { return nil }
        let fetched: CarState? = await withTaskGroup(of: CarState?.self) { group in
            group.addTask {
                guard let r = try? await ArcApi.carState(vin: vin, token: token),
                      r.ok else { return nil }
                return CarState.parse(r.json)
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let st = fetched, let locked = st.locked else { return nil }
        return (locked, st.reportedAt)
    }

    /// 锁钮点按计数 +1（单钮动画触发），失败/未下发时也给反馈
    private static func bumpLockTapCount(_ snap: inout CarSnapshot,
                                         key: String = "lock") {
        var counts = snap.widgetTapCounts ?? [:]
        counts[key, default: 0] += 1
        snap.widgetTapCounts = counts
    }

    static func run(_ control: ArcApi.Control,
                    sourceKey: String? = nil) async throws {
        let opening: Bool
        switch control {
        case .lock(let l): opening = !l
        case .ac(let on, _): opening = on
        case .window(let o): opening = o
        case .trunk(let o): opening = o
        case .seatHeat(let level, _): opening = level > 0
        case .seatVent(let level, _): opening = level > 0
        case .wheelHeat(let level): opening = level > 0
        case .frontDefrost(let on): opening = on
        case .rearDefrost(let on): opening = on
        case .find, .chargeLimit: opening = true
        }
        tapFeedback(opening: opening)
        // 分享授权同查：未激活/过期/错车/被停用，小组件也控不了车
        guard LicenseCore.isAuthorized else {
            record("未激活：打开 W控车完成激活后再试", control: control, ok: false, prev: nil)
            throw ApiError("还没激活：\(LicenseCore.unauthorizedMessage)")
        }
        let vin = Prefs.vin
        guard !Keychain.get("mainToken").isEmpty, !vin.isEmpty else {
            record("未同步：打开 W控车登录并刷新车况后再试", control: control, ok: false, prev: nil)
            throw ApiError("还没同步登录信息：请打开 W控车，登录并刷新一次车况，再用小组件控车")
        }
        // 防重复点：同一指令还在执行中（pending 未过期）直接忽略，
        // 不重复下发（以前图标不切换，用户以为没解锁反复点）。
        // 锁车/解锁是同一把锁：任一方向执行中，另一方向也先忽略，
        // 等执行完图标落地再点，不让两条反向指令打架。
        let initial = CarSnapshot.load()
        let isLock: Bool = {
            if case .lock = control { return true }
            return false
        }()
        if let until = initial.pendingUntil, until > Date(),
           initial.pendingKey == control.key
            || (isLock && (initial.pendingKey ?? "").hasPrefix("4:")) {
            return
        }
        // 锁钮：意图是显示状态的反面（显示已锁点它=想解锁）。
        // 下发前先拉最新状态再决定：最新已是目标状态就不重复下发
        // （只把显示纠正过来）；不是目标才发对应指令；拉不到最新
        // 状态则一条都不发并明示，绝不按过期快照改发锁车。
        // 刚下发过锁/解锁的保护期内云端还是旧值，以保护值为准。
        if case .lock(let target) = control {
            guard let latest = await fetchLatestLockState(vin: vin) else {
                var snap = CarSnapshot.load()
                bumpLockTapCount(&snap, key: sourceKey ?? "lock")
                snap.lastAction = "没拉到最新锁状态，未下发指令"
                snap.lastActionAt = Date()
                snap.updatedAt = Date()
                snap.save()
                WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
                throw ApiError("没拉到最新锁状态，未下发指令：打开 W控车刷新车况后再试")
            }
            var snap = CarSnapshot.load()
            let guarded = (snap.controlGuardUntil?["lock"] ?? .distantPast) > Date()
                ? snap.controlGuardValues?["lock"] : nil
            let current = guarded ?? latest.locked
            snap.locked = current
            if guarded == nil {
                snap.vehicleReportedAt = latest.reportedAt ?? snap.vehicleReportedAt
            }
            snap.updatedAt = Date()
            if current == target {
                bumpLockTapCount(&snap, key: sourceKey ?? "lock")
                snap.lastAction = target ? "已是锁定状态，未重复下发"
                                         : "已是解锁状态，未重复下发"
                snap.lastActionAt = Date()
                snap.save()
                WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
                return
            }
            snap.save()
        }
        let existing = CarSnapshot.load()
        // 操作前真值（失败回滚到它，不假设一定是目标值的反面：
        // 快照已是目标值时取反会滚错方向）
        let prev = (locked: existing.locked, acOn: existing.acOn,
                    windowOpen: existing.windowOpen, trunkOpen: existing.trunkOpen)
        // 先乐观更新小组件显示（点了立刻变图标），失败再回滚
        var snap = existing
        snap.pendingKey = control.key
        // 等终态回执最长约 25 秒，pending 须覆盖全程防重复下发
        snap.pendingUntil = Date().addingTimeInterval(35)
        // 只递增被点钮的计数：视图以它为单钮动画触发值，
        // 其它钮不变、不会跟着动。失败回滚状态但不回滚计数，
        // 回滚那一下同样有过渡动画，看得出变回去了。
        if let key = sourceKey ?? buttonKey(control) {
            var counts = snap.widgetTapCounts ?? [:]
            counts[key, default: 0] += 1
            snap.widgetTapCounts = counts
        }
        switch control {
        case .lock(let l): snap.locked = l
        case .ac(let on, _): snap.acOn = on
        case .window(let o): snap.windowOpen = o
        case .trunk(let o): snap.trunkOpen = o
        default: break
        }
        if let g = guardEntry(control) {
            var values = snap.controlGuardValues ?? [:]
            var untils = snap.controlGuardUntil ?? [:]
            values[g.key] = g.value
            untils[g.key] = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) + 90)
            snap.controlGuardValues = values
            snap.controlGuardUntil = untils
        }
        snap.lastAction = "\(control.name)：已发送，执行中…"
        snap.lastActionAt = Date()
        snap.updatedAt = Date()
        snap.save()
        WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
        do {
            // 必须等车辆终态回执：以前只等服务器收下指令就记成功，
            // 车辆上电时远程指令被车拒绝（CR=259）根本看不到，
            // 空调没开按钮却亮、还建 90 秒保护把假状态同步进 App
            // （2026-12-21 实机）。乐观图标已先落盘，等待期间有
            // 「执行中」反馈；无成功回执一律回滚，不冒充成功。
            let result = try await ArcApi.operate(control, vin: vin,
                                                  maxPollSeconds: 25,
                                                  waitReceipt: true) { _ in }
            guard result.confirmed else {
                // 无终态回执：回滚并如实记录未确认，不抛错免得
                // 系统再弹一层错误盖住小组件里的说明
                record(result.message, control: control, ok: false, prev: prev)
                return
            }
            record(result.message, control: control, ok: true, prev: prev)
        } catch {
            let m = (error as? ApiError)?.message ?? error.localizedDescription
            record(m, control: control, ok: false, prev: prev)
            throw ApiError(m)
        }
    }

    private static func record(_ text: String, control: ArcApi.Control, ok: Bool,
                               prev: (locked: Bool?, acOn: Bool?,
                                      windowOpen: Bool?, trunkOpen: Bool?)?) {
        var snap = CarSnapshot.load()
        snap.lastAction = text
        snap.lastActionAt = Date()
        snap.pendingKey = nil
        snap.pendingUntil = nil
        if !ok {
            // 失败回滚到操作前真值（无 prev 时才取反兜底），不误导
            switch control {
            case .lock(let l): snap.locked = prev?.locked ?? !l
            case .ac(let on, _): snap.acOn = prev?.acOn ?? !on
            case .window(let o): snap.windowOpen = prev?.windowOpen ?? !o
            case .trunk(let o): snap.trunkOpen = prev?.trunkOpen ?? !o
            default: break
            }
        }
        if let g = guardEntry(control) {
            var values = snap.controlGuardValues ?? [:]
            var untils = snap.controlGuardUntil ?? [:]
            if ok {
                values[g.key] = g.value
                untils[g.key] = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) + 90)
            } else {
                values.removeValue(forKey: g.key)
                untils.removeValue(forKey: g.key)
            }
            snap.controlGuardValues = values.isEmpty ? nil : values
            snap.controlGuardUntil = untils.isEmpty ? nil : untils
        }
        snap.updatedAt = Date()
        if ok {
            // 乐观更新锁车/空调状态，保护期内 App 刷新旧值不打回
            switch control {
            case .lock(let l): snap.locked = l
            case .ac(let on, _): snap.acOn = on
            case .window(let o): snap.windowOpen = o
            case .trunk(let o): snap.trunkOpen = o
            default: break
            }
            snap.ready = true
        }
        snap.save()
        WidgetCenter.shared.reloadTimelines(ofKind: "WCarWidget")
    }
}

struct LockCarIntent: AppIntent {
    static var title: LocalizedStringResource = "锁车/解锁"
    static var description = IntentDescription("在桌面小组件上锁车或解锁")

    @Parameter(title: "锁车")
    var lock: Bool

    /// 来源钮 key（lock=二合一/unlock=单独解锁/lockonly=单独上锁），
    /// 只决定点按动画落到哪个钮，指令本身同为明确方向锁/解锁
    @Parameter(title: "来源按钮")
    var source: String

    init() { lock = true; source = "lock" }
    init(lock: Bool, source: String = "lock") {
        self.lock = lock; self.source = source
    }

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.lock(lock), sourceKey: source)
        return .result()
    }
}

struct AcCarIntent: AppIntent {
    static var title: LocalizedStringResource = "开/关空调"
    static var description = IntentDescription("在桌面小组件上开或关空调（用 App 里设定的温度）")

    @Parameter(title: "开空调")
    var on: Bool

    init() { on = true }
    init(on: Bool) { self.on = on }

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.ac(on: on, temp: min(max(Prefs.acTemp, 16), 32)))
        return .result()
    }
}

struct FindCarIntent: AppIntent {
    static var title: LocalizedStringResource = "寻车"
    static var description = IntentDescription("在桌面小组件上寻车（鸣笛闪灯）")

    init() {}

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.find)
        return .result()
    }
}

struct WindowCarIntent: AppIntent {
    static var title: LocalizedStringResource = "开/关车窗"
    static var description = IntentDescription("在桌面小组件上开窗或关窗")

    @Parameter(title: "开窗")
    var open: Bool

    init() { open = false }
    init(open: Bool) { self.open = open }

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.window(open: open))
        return .result()
    }
}

struct TrunkCarIntent: AppIntent {
    static var title: LocalizedStringResource = "开/关后备箱"
    static var description = IntentDescription("在桌面小组件上开或关后备箱")

    @Parameter(title: "开后备箱")
    var open: Bool

    init() { open = true }
    init(open: Bool) { self.open = open }

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.trunk(open: open))
        return .result()
    }
}
