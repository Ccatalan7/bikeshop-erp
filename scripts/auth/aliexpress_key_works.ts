// Dice si una App Secret es la de esta App Key, con la misma prueba que hace el
// ERP antes de conectar. La clave entra por la entrada estándar y no viaja: lo que
// se manda a AliExpress es una firma. La usa save_copied_key.sh.
import { aliExpressKeyWorks } from "../../supabase/functions/_shared/aliexpress_connection.ts";

const secret = (await new Response(Deno.stdin.readable).text()).trim();
const works = await aliExpressKeyWorks({ key: Deno.args[0] ?? "", secret });
Deno.exit(works ? 0 : 1);
