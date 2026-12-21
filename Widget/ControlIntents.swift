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
    /// 点按触控反馈（v1.5.4 Yard 要求，v1.5.5 换马林巴音）：中等强度震动 + 一声短
    /// 提示音，在 perform 一开始触发、不等下发，手感跟手指同步。
    /// 提示音走系统声音服务（AudioServicesPlaySystemSound）：跟随
    /// 手机响铃/静音模式，响铃出声、静音不出声，音量跟铃声走，
    /// 不用读静音开关（iOS 也没有公开 API 读）。样本是 Yard 试听选定的
    /// 4 号柔和马林巴短音（小音量）内嵌 base64，首次点按写临时文件注册成系统声音。
    /// 限制如实说：小组件按钮在扩展进程执行，系统可能抑制震动
    /// 和声音，出不出以实机为准；被抑制无副作用，动画反馈仍在。
    private static var tapSoundID: SystemSoundID = 0
    private static func tapFeedback() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred(intensity: 0.8)
        if tapSoundID == 0 {
            let b64 = ""
        + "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"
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
        + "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"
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
                    .appendingPathComponent("wcar-tap.wav")
                try? data.write(to: url)
                AudioServicesCreateSystemSoundID(url as CFURL, &tapSoundID)
            }
        }
        if tapSoundID != 0 { AudioServicesPlaySystemSound(tapSoundID) }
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
    private static func bumpLockTapCount(_ snap: inout CarSnapshot) {
        var counts = snap.widgetTapCounts ?? [:]
        counts["lock", default: 0] += 1
        snap.widgetTapCounts = counts
    }

    static func run(_ control: ArcApi.Control) async throws {
        tapFeedback()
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
                bumpLockTapCount(&snap)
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
                bumpLockTapCount(&snap)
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
        snap.pendingUntil = Date().addingTimeInterval(10)
        // 只递增被点钮的计数：视图以它为单钮动画触发值，
        // 其它钮不变、不会跟着动。失败回滚状态但不回滚计数，
        // 回滚那一下同样有过渡动画，看得出变回去了。
        if let key = buttonKey(control) {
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
            // 只等下发、不等车辆回执：perform 一返回系统就落地乐观图标，
            // 以前等回执最长 18 秒，空调/后备箱/寻车点了像没反应。
            // 下发失败仍抛错回滚；已下发后车辆终态靠 App 刷新纠正。
            let msg = try await ArcApi.operate(control, vin: vin,
                                               waitReceipt: false) { _ in }
            record(msg.message, control: control, ok: true, prev: prev)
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

    init() { lock = true }
    init(lock: Bool) { self.lock = lock }

    func perform() async throws -> some IntentResult {
        try await WidgetControl.run(.lock(lock))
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
