import { GetObjectCommand, NoSuchKey, S3Client } from "@aws-sdk/client-s3";

// Edition photos, from the private S3 bucket that Amplify's S3 integration
// connects (it sets both variables and lets the site's role read the bucket).
// The bucket can't be listed or read directly, and names are content hashes.
const NAME = /^[0-9a-f]{32}\.jpg$/;

let s3: S3Client | undefined;

export async function GET(_request: Request, ctx: RouteContext<"/edition-images/[name]">) {
  const { name } = await ctx.params;
  const { BUCKET_NAME, BUCKET_REGION } = process.env;
  if (!BUCKET_NAME || !NAME.test(name)) return new Response(null, { status: 404 });

  s3 ??= new S3Client({ region: BUCKET_REGION });
  try {
    const photo = await s3.send(new GetObjectCommand({ Bucket: BUCKET_NAME, Key: name }));
    return new Response(photo.Body!.transformToWebStream(), {
      headers: {
        "content-type": "image/jpeg",
        "cache-control": "public, max-age=31536000, immutable",
        ...(photo.ContentLength && { "content-length": String(photo.ContentLength) }),
      },
    });
  } catch (error) {
    if (error instanceof NoSuchKey) return new Response(null, { status: 404 });
    throw error;
  }
}
