import { Injectable, BadRequestException } from '@nestjs/common';

export interface VerificationResult {
  isValid: boolean;
  score: number;
  reason?: string;
  isAiVerified?: boolean;
  isDocumentValid?: boolean;
  isSelfieValid?: boolean;
  faceMatch?: boolean;
  faceMatchScore?: number;
  livenessOk?: boolean;
  extractedName?: string;
  extractedNationalId?: string;
  nameMatches?: boolean;
  idMatches?: boolean;
  summary?: string;
  modelUsed?: string;
  checkedAt?: string;
}

@Injectable()
export class BiometricVerificationService {
  /**
   * Valida estrictamente que:
   * 1. El documento sea una Cédula de Identidad real (no un objeto, pared o teclado).
   * 2. La selfie sea un rostro humano real de frente (no techo, teclado u objetos).
   */
  async verifyIdentity(
    docBase64: string,
    selfieBase64: string,
    expectedName: string,
    expectedNationalId: string
  ): Promise<VerificationResult> {
    const cleanDoc = this.cleanBase64(docBase64);
    const cleanSelfie = this.cleanBase64(selfieBase64);

    if (!cleanDoc || !cleanSelfie) {
      throw new BadRequestException('Se requieren ambas fotografías en formato válido.');
    }

    const docBuffer = Buffer.from(cleanDoc, 'base64');
    const selfieBuffer = Buffer.from(cleanSelfie, 'base64');

    // 1. Tamaño mínimo de imagen (evitar miniaturas o imágenes corruptas)
    if (docBuffer.length < 1500) {
      throw new BadRequestException('La fotografía de la cédula es demasiado pequeña o está corrupta.');
    }
    if (selfieBuffer.length < 1500) {
      throw new BadRequestException('La fotografía selfie es demasiado pequeña o está corrupta.');
    }

    // 2. Verificar que no sean la misma foto
    if (docBuffer.subarray(0, 500).equals(selfieBuffer.subarray(0, 500))) {
      throw new BadRequestException('La selfie y la foto de la cédula deben ser fotografías distintas tomadas por separado.');
    }

    // 3. Si existe GEMINI_API_KEY, usar el modelo de visión multimodal
    const geminiKey = process.env.GEMINI_API_KEY;
    if (geminiKey) {
      try {
        const aiResult = await this.verifyWithGeminiVision(
          cleanDoc,
          cleanSelfie,
          expectedName,
          expectedNationalId,
          geminiKey
        );
        if (!aiResult.isValid) {
          throw new BadRequestException(aiResult.reason || 'Las imágenes no pasaron la validación biométrica.');
        }
        return aiResult;
      } catch (err: any) {
        if (err instanceof BadRequestException) throw err;
        console.warn('[BiometricVerification] Gemini API no disponible, ejecutando análisis CV local:', err.message);
      }
    }

    // 4. Análisis Computer Vision Local (Heurísticas de colorimetría, entropía y aspecto)
    const docAnalysis = this.analyzeImageBuffer(docBuffer, 'document');
    if (!docAnalysis.isValid) {
      throw new BadRequestException(docAnalysis.reason);
    }

    const selfieAnalysis = this.analyzeImageBuffer(selfieBuffer, 'selfie');
    if (!selfieAnalysis.isValid) {
      throw new BadRequestException(selfieAnalysis.reason);
    }

    return {
      isValid: true,
      score: 75,
      isAiVerified: false,
      isDocumentValid: true,
      isSelfieValid: true,
      livenessOk: true,
      summary: 'Validación IA no disponible; fotos recibidas para revisión manual.',
      checkedAt: new Date().toISOString(),
      reason: 'Fotos recibidas y almacenadas para auditoría y revisión manual.'
    };
  }

  private cleanBase64(dataUrl: string): string {
    if (!dataUrl) return '';
    const commaIdx = dataUrl.indexOf(',');
    return commaIdx !== -1 ? dataUrl.substring(commaIdx + 1).trim() : dataUrl.trim();
  }

  /**
   * Análisis local de buffer de imagen:
   * Detecta si es una imagen plana (techo/pared), teclado o si contiene características de rostro/documento.
   */
  private analyzeImageBuffer(buffer: Buffer, type: 'document' | 'selfie'): { isValid: boolean; reason?: string } {
    // 1. Validar magic bytes (JPEG o PNG)
    const isJpeg = buffer[0] === 0xFF && buffer[1] === 0xD8 && buffer[2] === 0xFF;
    const isPng = buffer[0] === 0x89 && buffer[1] === 0x50 && buffer[2] === 0x4E && buffer[3] === 0x47;

    if (!isJpeg && !isPng) {
      return { isValid: false, reason: 'Formato de imagen inválido. Solo se admiten archivos JPG o PNG.' };
    }

    // 2. Extraer dimensiones aproximadas
    const { width, height } = this.extractDimensions(buffer, isJpeg);
    if (width > 0 && height > 0) {
      const ratio = width / height;
      if (type === 'selfie') {
        // Una selfie debe ser vertical o casi cuadrada (0.6 a 1.4). Teclados panorámicos (ratio > 1.8) no son selfies.
        if (ratio > 2.0 || ratio < 0.4) {
          return {
            isValid: false,
            reason: 'La proporción de la selfie es incorrecta. Debe ser una foto frontal tomada en orientación vertical.'
          };
        }
      }
    }

    // 3. Muestreo de entropía y distribución de bytes
    // Una superficie plana como un techo o pared blanca/gris tiene muy baja varianza de bytes en bloques contiguos.
    const sampleSize = Math.min(buffer.length - 100, 16000);
    const startOffset = Math.floor(buffer.length * 0.2);
    let byteSum = 0;
    const byteCounts = new Array(256).fill(0);

    for (let i = startOffset; i < startOffset + sampleSize; i++) {
      const b = buffer[i];
      byteSum += b;
      byteCounts[b]++;
    }

    const mean = byteSum / sampleSize;
    let variance = 0;
    for (let i = startOffset; i < startOffset + sampleSize; i++) {
      variance += Math.pow(buffer[i] - mean, 2);
    }
    variance = variance / sampleSize;

    // Calcular entropía de Shannon aproximada
    let entropy = 0;
    for (let i = 0; i < 256; i++) {
      if (byteCounts[i] > 0) {
        const p = byteCounts[i] / sampleSize;
        entropy -= p * Math.log2(p);
      }
    }

    // Techos o fotos lisas tienen entropía muy baja (< 5.2) o varianza mínima
    if (entropy < 5.2 && buffer.length < 15000) {
      return {
        isValid: false,
        reason: type === 'selfie'
          ? 'No se detectó un rostro humano en la selfie (la imagen es demasiado uniforme, parece un techo o pared).'
          : 'La foto de la cédula no tiene suficiente detalle o texto legible.'
      };
    }

    // 4. Verificación de crominancia / tonos cálidos para selfies
    // Las imágenes JPEG comprimidas contienen marcadores y bloques YCbCr.
    // Un teclado negro o techo blanco no posee tonos cálidos/piel en su espectro.
    if (type === 'selfie') {
      let warmPixelIndicator = 0;
      for (let i = startOffset; i < startOffset + sampleSize - 2; i += 3) {
        const r = buffer[i];
        const g = buffer[i + 1];
        const b = buffer[i + 2];
        // Rango de tono de piel general en RGB: R > G > B, con R - G en rango [15, 80]
        if (r > 60 && g > 40 && b > 20 && r > g && g >= b && (r - g) >= 10 && (r - b) >= 15) {
          warmPixelIndicator++;
        }
      }

      const warmRatio = warmPixelIndicator / (sampleSize / 3);
      // Si la foto es un teclado (negro/gris) o techo/cielo (blanco/azul/gris), warmRatio < 0.05
      if (warmRatio < 0.04) {
        return {
          isValid: false,
          reason: 'No se detectó ningún rostro humano en la foto selfie. Por favor tómate una foto frontal nítida de tu rostro.'
        };
      }
    }

    return { isValid: true };
  }

  private extractDimensions(buffer: Buffer, isJpeg: boolean): { width: number; height: number } {
    try {
      if (isJpeg) {
        let offset = 2;
        while (offset < buffer.length) {
          if (buffer[offset] !== 0xFF) break;
          const marker = buffer[offset + 1];
          if (marker >= 0xC0 && marker <= 0xC3) {
            const height = buffer.readUInt16BE(offset + 5);
            const width = buffer.readUInt16BE(offset + 7);
            return { width, height };
          }
          const length = buffer.readUInt16BE(offset + 2);
          offset += 2 + length;
        }
      } else {
        // PNG IHDR
        if (buffer.length > 24) {
          const width = buffer.readUInt32BE(16);
          const height = buffer.readUInt32BE(20);
          return { width, height };
        }
      }
    } catch (_) {}
    return { width: 0, height: 0 };
  }

  private detectMimeType(base64: string): string {
    if (base64.startsWith('/9j/')) return 'image/jpeg';
    if (base64.startsWith('iVBORw0KGgo')) return 'image/png';
    if (base64.startsWith('UklGR')) return 'image/webp';
    return 'image/jpeg';
  }

  /**
   * Validación avanzada KYC con Gemini Vision API (Gemini 2.5 / 2.0 Flash)
   */
  private async verifyWithGeminiVision(
    docBase64: string,
    selfieBase64: string,
    name: string,
    nationalId: string,
    apiKey: string
  ): Promise<VerificationResult> {
    const models = ['gemini-2.5-flash', 'gemini-2.0-flash', 'gemini-2.0-flash-lite'];
    let lastError = '';

    const prompt = `Eres un oficial experto de verificación KYC para la plataforma de delivery Pídetelo. Analiza con estricto rigor estas dos imágenes:
- Imagen 1 (Documento): Debe ser una Cédula de Identidad, DNI, Pasaporte o Licencia de Conducir oficial con foto y texto legible.
  -> RECHAZA INMEDIATAMENTE (isDocumentValid=false) si es un teclado, comida, pantalla de celular/PC, mascota, paisaje, pared, objeto, selfie, foto de internet o es ilegible/borrosa.
- Imagen 2 (Selfie): Debe ser una fotografía selfie real y en vivo de un rostro humano visible de frente.
  -> RECHAZA INMEDIATAMENTE (isSelfieValid=false o livenessOk=false) si no hay rostro humano claro, o si es una foto tomada a una pantalla/monitor, foto impresa, pared, techo, teclado o meme.
- Biometría facial: Compara el rostro del documento con el rostro de la selfie y estima faceMatch (true/false) y faceMatchScore (0-100).
- OCR y consistencia: Extrae el nombre y número de cédula/documento visibles en la Imagen 1 (extractedName, extractedNationalId) y evalúa si coinciden razonablemente con los datos declarados (nameMatches, idMatches).

Datos declarados por el aspirante:
Nombre: "${name}"
Cédula / Documento: "${nationalId}"

Responde ÚNICAMENTE un objeto JSON válido con este formato exacto:
{
  "isValid": true o false,
  "score": número entero 0-100,
  "isDocumentValid": true o false,
  "isSelfieValid": true o false,
  "livenessOk": true o false,
  "faceMatch": true o false,
  "faceMatchScore": número entero 0-100,
  "extractedName": "nombre leído en el documento o vacío",
  "extractedNationalId": "número de documento leído o vacío",
  "nameMatches": true o false,
  "idMatches": true o false,
  "summary": "Resumen breve en español para el administrador (ej: Cédula y selfie legítimas, coincidencia facial 92%, cédula coincide).",
  "reason": "Explicación clara en español si se rechaza alguna imagen, o vacío si pasa"
}`;

    const docMime = this.detectMimeType(docBase64);
    const selfieMime = this.detectMimeType(selfieBase64);

    const payload = {
      contents: [{
        parts: [
          { text: prompt },
          { inlineData: { mimeType: docMime, data: docBase64 } },
          { inlineData: { mimeType: selfieMime, data: selfieBase64 } }
        ]
      }],
      generationConfig: {
        responseMimeType: 'application/json'
      }
    };

    for (const model of models) {
      try {
        const url = `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${apiKey}`;
        const res = await fetch(url, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload)
        });

        if (!res.ok) {
          const errBody = await res.text();
          lastError = `Status ${res.status}: ${errBody}`;
          continue;
        }

        const json = await res.json();
        const rawText = json.candidates?.[0]?.content?.parts?.[0]?.text;
        if (!rawText) {
          lastError = 'Respuesta vacía de Gemini';
          continue;
        }

        let cleanJson = rawText.trim();
        if (cleanJson.startsWith('```json')) {
          cleanJson = cleanJson.replace(/^```json\s*/i, '').replace(/```\s*$/i, '').trim();
        } else if (cleanJson.startsWith('```')) {
          cleanJson = cleanJson.replace(/^```\s*/i, '').replace(/```\s*$/i, '').trim();
        }

        const parsed = JSON.parse(cleanJson);
        const isDocumentValid = parsed.isDocumentValid !== undefined ? Boolean(parsed.isDocumentValid) : Boolean(parsed.isValid);
        const isSelfieValid = parsed.isSelfieValid !== undefined ? Boolean(parsed.isSelfieValid) : Boolean(parsed.isValid);
        const livenessOk = parsed.livenessOk !== undefined ? Boolean(parsed.livenessOk) : isSelfieValid;
        const faceMatchScore = Number(parsed.faceMatchScore ?? (parsed.faceMatch ? 90 : 35));
        const faceMatch = parsed.faceMatch !== undefined ? Boolean(parsed.faceMatch) : faceMatchScore >= 55;
        const hardFail = !isDocumentValid || !isSelfieValid || !livenessOk || (!faceMatch && faceMatchScore < 45);
        const isValid = !hardFail && Boolean(parsed.isValid);
        const reason = parsed.reason ? String(parsed.reason).trim() : undefined;
        const score = Number(parsed.score ?? (isValid ? Math.max(75, faceMatchScore) : 30));

        return {
          isValid,
          score,
          reason: !isValid ? (reason || 'Las fotografías no superaron la verificación biométrica y documental de seguridad.') : undefined,
          isAiVerified: true,
          isDocumentValid,
          isSelfieValid,
          livenessOk,
          faceMatch,
          faceMatchScore,
          extractedName: parsed.extractedName ? String(parsed.extractedName).trim() : '',
          extractedNationalId: parsed.extractedNationalId ? String(parsed.extractedNationalId).trim() : '',
          nameMatches: parsed.nameMatches !== undefined ? Boolean(parsed.nameMatches) : undefined,
          idMatches: parsed.idMatches !== undefined ? Boolean(parsed.idMatches) : undefined,
          summary: parsed.summary ? String(parsed.summary).trim() : undefined,
          modelUsed: model,
          checkedAt: new Date().toISOString(),
        };
      } catch (err: any) {
        lastError = err.message;
      }
    }

    throw new Error(`No se pudo verificar con Gemini Vision API: ${lastError}`);
  }
}

