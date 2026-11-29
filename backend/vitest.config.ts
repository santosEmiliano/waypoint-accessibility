import { defineConfig } from "vitest/config";

// Las pruebas de integración usan la misma BD real: si corren al mismo tiempo, la limpieza de unas
// (borrar sus reportes e historial) choca con las inserciones de otras y MySQL aborta una transacción
// por deadlock de vez en cuando. Por eso esas corren una tras otra; las unitarias siguen en paralelo.
export default defineConfig({
  test: {
    projects: [
      {
        extends: true,
        test: {
          name: "unitarias",
          include: ["tests/**/*.test.ts"],
          exclude: ["tests/**/*.integracion.test.ts"],
        },
      },
      {
        extends: true,
        test: {
          name: "integracion",
          include: ["tests/**/*.integracion.test.ts"],
          fileParallelism: false,
        },
      },
    ],
  },
});
