// Revisión de opcionesAdaptador: URLs con caracteres especiales en el usuario o la contraseña.
// Complementa tests/prisma.test.ts. No necesita la BD.
import { describe, expect, it } from "vitest";
import { opcionesAdaptador } from "../src/db/prisma";

describe("opcionesAdaptador: casos borde de DATABASE_URL", () => {
  it("decodifica los caracteres codificados del usuario y la contrasena (@ : / # %)", () => {
    const opciones = opcionesAdaptador("mysql://us%40r:a%40b%3Ac%2Fd%23e%25@127.0.0.1:3307/waypoint");
    expect(opciones.user).toBe("us@r");
    expect(opciones.password).toBe("a@b:c/d#e%");
    expect(opciones.host).toBe("127.0.0.1");
    expect(opciones.database).toBe("waypoint");
  });

  it("los parametros de la URL no se cuelan en el nombre de la BD", () => {
    expect(opcionesAdaptador("mysql://u:p@127.0.0.1:3307/waypoint?connection_limit=50").database).toBe("waypoint");
  });

  it("el limite de conexiones es 5 aunque la URL pida otro (lo fija el adaptador, no la URL)", () => {
    expect(opcionesAdaptador("mysql://u:p@127.0.0.1:3307/waypoint?connection_limit=50").connectionLimit).toBe(5);
  });

  it.each(["mysql.local", "mysql-remoto", "127.0.0.10", "localhost.ejemplo.com"])(
    "un host que solo se parece a uno local (%s) no permite pedir la llave RSA",
    (host) => {
      expect(opcionesAdaptador(`mysql://u:p@${host}:3306/waypoint`).allowPublicKeyRetrieval).toBe(false);
    },
  );
});
