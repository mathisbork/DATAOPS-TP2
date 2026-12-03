require('dotenv').config({ quiet: true });
const mysql = require('mysql2/promise');

describe('Qualité des données - Base db_clean', () => {
  let connection;

  beforeAll(async () => {
    connection = await mysql.createConnection({
      host: process.env.DB_HOST || '127.0.0.1',
      port: Number(process.env.DB_PORT) || 3307,
      user: process.env.DB_USER || 'root',
      password: process.env.DB_PASSWORD || 'passpass',
      database: process.env.DB_NAME || 'db_clean',
      allowPublicKeyRetrieval: true,
    });
  });

  afterAll(async () => {
    if (connection) {
      await connection.end();
    }
  });

  test('la table users contient bien des enregistrements', async () => {
    const [rows] = await connection.execute('SELECT COUNT(*) AS total FROM users');
    expect(Number(rows[0].total)).toBeGreaterThan(0);
  });

  test('aucun utilisateur ne possède un email NULL ou vide', async () => {
    const [rows] = await connection.execute(`
      SELECT COUNT(*) AS invalid_count
      FROM users
      WHERE email IS NULL OR TRIM(email) = ''
    `);
    expect(Number(rows[0].invalid_count)).toBe(0);
  });

  test('aucun doublon d\'email n\'existe dans db_clean.users', async () => {
    const [stats] = await connection.execute(`
      SELECT
        COUNT(*) AS total,
        COUNT(DISTINCT LOWER(TRIM(email))) AS distinct_emails
      FROM users
    `);
    expect(Number(stats[0].total) - Number(stats[0].distinct_emails)).toBe(0);

    const [duplicates] = await connection.execute(`
      SELECT LOWER(TRIM(email)) AS email, COUNT(*) AS occurrences
      FROM users
      GROUP BY LOWER(TRIM(email))
      HAVING occurrences > 1
    `);
    expect(duplicates.length).toBe(0);
  });

  test('aucun doublon d\'identifiant (id) n\'existe dans db_clean.users', async () => {
    const [stats] = await connection.execute(`
      SELECT
        COUNT(*) AS total,
        COUNT(DISTINCT id) AS distinct_ids
      FROM users
    `);
    expect(Number(stats[0].total) - Number(stats[0].distinct_ids)).toBe(0);
  });

  test('tous les emails sont normalisés (minuscules, sans espaces) et contiennent un @', async () => {
    const [rows] = await connection.execute(`
      SELECT COUNT(*) AS malformed_count
      FROM users
      WHERE email != LOWER(TRIM(email)) OR email NOT LIKE '%@%.%'
    `);
    expect(Number(rows[0].malformed_count)).toBe(0);
  });
});
