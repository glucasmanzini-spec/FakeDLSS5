/*
    FakeDLSS5.fx  v3  -  "DLSS 5 (RTX 5090)" FAKE para ReShade
    Funciona em QUALQUER GPU e em DX9 / DX10 / DX11 (e OpenGL/Vulkan via ReShade).
    Usa so o backbuffer, Shader Model 3.0. Sem sliders: ja vem ajustado.

    AVISO: nao e DLSS real e NAO aumenta FPS. Imita apenas o visual.
*/

#include "ReShade.fxh"

// ---------------- Preset RTX 5090 (fixo) ----------------
#define AA_STRENGTH   0.95
#define AA_THRESHOLD  0.04
#define SHARPNESS     0.75
#define DETAIL        0.35
#define DETAIL_LIMIT  0.12
#define CLARITY       0.25
#define CONTRAST      0.14
#define VIBRANCE      0.18

float Luma(float3 c)
{
    return dot(c, float3(0.299, 0.587, 0.114));
}

float3 Fetch(float2 uv)
{
    return tex2Dlod(ReShade::BackBuffer, float4(uv, 0.0, 0.0)).rgb;
}

// Passe 1: Anti-Aliasing por borda
float3 PS_AA(float4 vpos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
    float2 px = BUFFER_PIXEL_SIZE;

    float3 cC  = Fetch(uv);
    float3 cN  = Fetch(uv + float2( 0.0, -px.y));
    float3 cS  = Fetch(uv + float2( 0.0,  px.y));
    float3 cW  = Fetch(uv + float2(-px.x, 0.0));
    float3 cE  = Fetch(uv + float2( px.x, 0.0));
    float3 cNW = Fetch(uv + float2(-px.x, -px.y));
    float3 cNE = Fetch(uv + float2( px.x, -px.y));
    float3 cSW = Fetch(uv + float2(-px.x,  px.y));
    float3 cSE = Fetch(uv + float2( px.x,  px.y));

    float lC  = Luma(cC);
    float lN  = Luma(cN);
    float lS  = Luma(cS);
    float lW  = Luma(cW);
    float lE  = Luma(cE);
    float lNW = Luma(cNW);
    float lNE = Luma(cNE);
    float lSW = Luma(cSW);
    float lSE = Luma(cSE);

    float lMin = min(lC, min(min(lN, lS), min(lE, lW)));
    float lMax = max(lC, max(max(lN, lS), max(lE, lW)));
    float range = lMax - lMin;

    float edge = smoothstep(AA_THRESHOLD, AA_THRESHOLD * 3.0, range);

    float edgeH = abs(lNW + lNE - 2.0 * lN)
                + 2.0 * abs(lW + lE - 2.0 * lC)
                + abs(lSW + lSE - 2.0 * lS);
    float edgeV = abs(lNW + lSW - 2.0 * lW)
                + 2.0 * abs(lN + lS - 2.0 * lC)
                + abs(lNE + lSE - 2.0 * lE);

    float isHoriz = step(edgeV, edgeH);
    float2 dir = lerp(float2(px.x, 0.0), float2(0.0, px.y), isHoriz);

    float3 blur = (Fetch(uv + dir * 0.5) + Fetch(uv - dir * 0.5)) * 0.5;
    float3 avg = (cN + cS + cW + cE + cNW + cNE + cSW + cSE + cC) / 9.0;
    float3 aa = lerp(blur, avg, 0.35);

    return lerp(cC, aa, edge * AA_STRENGTH);
}

// Passe 2: Nitidez adaptativa (CAS) + Detalhe
float3 PS_Sharpen(float4 vpos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
    float2 px = BUFFER_PIXEL_SIZE;

    float3 c = Fetch(uv);
    float3 n = Fetch(uv + float2( 0.0, -px.y));
    float3 s = Fetch(uv + float2( 0.0,  px.y));
    float3 w = Fetch(uv + float2(-px.x, 0.0));
    float3 e = Fetch(uv + float2( px.x, 0.0));

    float3 mn = min(min(n, w), min(min(c, e), s));
    float3 mx = max(max(n, w), max(max(c, e), s));

    float3 amp = sqrt(saturate(min(mn, 1.0 - mx) / (mx + 0.0001)));
    float peak = -1.0 / lerp(8.0, 5.0, SHARPNESS);
    float3 wgt = amp * peak;

    float3 result = ((n + w + e + s) * wgt + c) / (1.0 + 4.0 * wgt);

    float3 nw = Fetch(uv + float2(-px.x, -px.y));
    float3 ne = Fetch(uv + float2( px.x, -px.y));
    float3 sw = Fetch(uv + float2(-px.x,  px.y));
    float3 se = Fetch(uv + float2( px.x,  px.y));

    float3 blur = (c * 4.0 + (n + s + w + e) * 2.0 + nw + ne + sw + se) / 16.0;
    float3 diff = clamp(c - blur, -DETAIL_LIMIT, DETAIL_LIMIT);
    result += diff * DETAIL * 2.0;

    return saturate(result);
}

// Passe 3: Look (clarity + contraste + vibrance)
float3 PS_Look(float4 vpos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
    float2 px = BUFFER_PIXEL_SIZE * 3.0;

    float3 c = Fetch(uv);

    float3 b = Fetch(uv + float2( px.x, 0.0))
             + Fetch(uv + float2(-px.x, 0.0))
             + Fetch(uv + float2( 0.0,  px.y))
             + Fetch(uv + float2( 0.0, -px.y))
             + Fetch(uv + float2( px.x,  px.y))
             + Fetch(uv + float2(-px.x,  px.y))
             + Fetch(uv + float2( px.x, -px.y))
             + Fetch(uv + float2(-px.x, -px.y));
    float3 blur = (b + c) / 9.0;

    float l  = Luma(c);
    float lb = Luma(blur);
    float midMask = 1.0 - abs(l * 2.0 - 1.0);
    c = saturate(c + (l - lb) * CLARITY * midMask * 1.5);

    float3 sc = c * c * (3.0 - 2.0 * c);
    c = lerp(c, sc, CONTRAST);

    float cmx = max(c.r, max(c.g, c.b));
    float cmn = min(c.r, min(c.g, c.b));
    float sat = cmx - cmn;
    float l2 = Luma(c);
    c = lerp(float3(l2, l2, l2), c, 1.0 + VIBRANCE * (1.0 - sat));

    return saturate(c);
}

technique FakeDLSS5 <
    ui_label = "Fake DLSS 5 (RTX 5090)";
    ui_tooltip = "Simulacao visual de DLSS no estilo RTX 5090.\n"
                 "Funciona em qualquer GPU. Nao e DLSS real e nao aumenta FPS.";
>
{
    pass AA
    {
        VertexShader = PostProcessVS;
        PixelShader  = PS_AA;
    }
    pass Sharpen
    {
        VertexShader = PostProcessVS;
        PixelShader  = PS_Sharpen;
    }
    pass Look
    {
        VertexShader = PostProcessVS;
        PixelShader  = PS_Look;
    }
}
